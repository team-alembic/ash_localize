if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Changes.PutTranslation do
    @moduledoc """
    A change that sets the translations of one locale and keeps the other locales.

    The action takes the locale and a map of field to value as arguments. The values
    are merged into that locale's translations, so fields not given keep their
    translation; a `nil` or empty value removes that field's translation, so the base
    attribute shows through again. The merged map is cast by
    `AshLocalize.Types.Translations`, so every value is held to its base
    attribute's type and constraints.

    The change also checks what the type cannot, because it needs the changeset or the
    record:

    * a `locales` function in the `translations` section is called with the changeset,
      and the locale must be one it returns, and

    * a `default_locale` function is called with the record as the change leaves it,
      and the locale must not be the one it returns, since the base attributes hold that
      language.

        update :put_translation do
          argument :locale, :string, allow_nil?: false
          argument :translation, :map, allow_nil?: false
          change AshLocalize.Changes.PutTranslation
        end

    On AshPostgres the change runs atomically: the values are cast in Elixir and merged
    into the `jsonb` column in the database. It runs in Elixir instead, and the action
    needs `require_atomic? false`, on any other data layer, since Ash has no map merge
    every data layer can run, and for a resource whose `default_locale` is a function,
    which needs the record to resolve. The atomic path needs the `"ash-functions"`
    extension in the repo's `installed_extensions`, as AshPostgres sets up by default.

    ## Options

      * `:locale` — the name of the argument holding the locale. Defaults to `:locale`.
      * `:values` — the name of the argument holding the map of field to value.
        Defaults to `:translation`.

    """

    use Ash.Resource.Change

    alias Ash.Error.Changes.InvalidArgument
    alias Ash.Resource.Info
    alias AshLocalize.Translations.Jsonb
    alias AshLocalize.Translations.RuntimeLocales
    alias AshLocalize.Types.Translations

    @default_opts [locale: :locale, values: :translation]

    @impl Ash.Resource.Change
    def init(opts) do
      opts = Keyword.merge(@default_opts, opts)

      if is_atom(opts[:locale]) and is_atom(opts[:values]) do
        {:ok, opts}
      else
        {:error, "#{inspect(__MODULE__)} takes argument names as the :locale and :values options"}
      end
    end

    @impl Ash.Resource.Change
    def change(changeset, opts, _context) do
      locale = Ash.Changeset.get_argument(changeset, opts[:locale])
      values = Ash.Changeset.get_argument(changeset, opts[:values])

      case merged_translations(changeset, locale, values) do
        {:ok, container, translations} ->
          Ash.Changeset.change_attribute(changeset, container, translations)

        {:error, message} ->
          Ash.Changeset.add_error(changeset, field: opts[:locale], message: message)
      end
    end

    # On AshPostgres the values are cast here and merged in the database. A function
    # default locale needs the record to resolve, which an atomic update may not have,
    # so such a resource runs the change in Elixir.
    @impl Ash.Resource.Change
    def atomic(changeset, opts, _context) do
      resource = changeset.resource

      cond do
        not Jsonb.postgres?(resource) ->
          {:not_atomic,
           "#{inspect(__MODULE__)} merges translations atomically only on AshPostgres"}

        function_default_locale?(resource) ->
          {:not_atomic,
           "#{inspect(__MODULE__)} needs the record to check a function default locale"}

        true ->
          atomic_merge(changeset, opts)
      end
    end

    defp function_default_locale?(resource) do
      match?({_module, _function, _arguments}, RuntimeLocales.option(resource, :default_locale))
    end

    defp atomic_merge(changeset, opts) do
      locale = Ash.Changeset.get_argument(changeset, opts[:locale])
      values = Ash.Changeset.get_argument(changeset, opts[:values])

      case atomic_values(changeset, locale, values) do
        {:ok, container, locale_id, set, removed} ->
          fields = Enum.map(changeset.resource.__trans__(:fields), &Atom.to_string/1)

          key = Translations.stored_key(locale_id)

          {:atomic, %{container => Jsonb.merge_locale(container, key, set, removed, fields)}}

        {:error, message} ->
          {:error, InvalidArgument.exception(field: opts[:locale], message: message)}
      end
    end

    # The values to set are cast through the type with the attribute's own constraints,
    # which enforces the fields, the base attributes' constraints and a literal default
    # or locale list. A field given as nil or empty is one to remove.
    defp atomic_values(changeset, locale, values) do
      resource = changeset.resource
      container = resource.__trans__(:container)

      with {:ok, locale_id} <- Translations.locale_id(locale),
           :ok <- RuntimeLocales.check(changeset, [locale_id]),
           {:ok, values} <- translation_values(values),
           {set, removed} = split_removals(values),
           :ok <- translatable_fields(resource, removed),
           {:ok, cast_values} <- cast_set(resource, container, locale_id, set) do
        {:ok, container, locale_id, cast_values, removed ++ dropped_fields(set, cast_values)}
      end
    end

    # A value the type casts to nil or empty, such as a whitespace-only string, is
    # dropped by the cast and so removes its field, as it does on the Elixir path.
    defp dropped_fields(set, cast_values) do
      set
      |> Map.keys()
      |> Enum.reject(&Map.has_key?(cast_values, &1))
    end

    defp split_removals(values) do
      {removed, set} = Enum.split_with(values, fn {_field, value} -> value in [nil, ""] end)
      {Map.new(set), Enum.map(removed, &elem(&1, 0))}
    end

    defp translatable_fields(resource, fields) do
      known = Enum.map(resource.__trans__(:fields), &Atom.to_string/1)

      case Enum.reject(fields, &(&1 in known)) do
        [] -> :ok
        [field | _rest] -> {:error, "#{inspect(field)} is not a translatable field"}
      end
    end

    defp cast_set(resource, container, locale_id, set) do
      constraints = Info.attribute(resource, container).constraints
      Translations.cast_locale_values(locale_id, set, constraints)
    end

    defp merged_translations(changeset, locale, values) do
      resource = changeset.resource
      container = resource.__trans__(:container)

      with {:ok, locale_id} <- Translations.locale_id(locale),
           :ok <- RuntimeLocales.check(changeset, [locale_id]),
           {:ok, values} <- translation_values(values) do
        current = Ash.Changeset.get_attribute(changeset, container) || %{}
        stored = translatable_values(Translations.fetch_locale(current, locale_id), resource)
        merged = Map.merge(stored, values)

        {:ok, container, Translations.put_locale_values(current, locale_id, merged)}
      end
    end

    # The stored values of the locale being written, less any field the resource no
    # longer translates, which would otherwise fail the write on a field the caller
    # never gave.
    defp translatable_values(values, resource) when is_map(values) and not is_struct(values) do
      fields = Enum.map(resource.__trans__(:fields), &Atom.to_string/1)
      Map.filter(values, fn {field, _value} -> to_string(field) in fields end)
    end

    defp translatable_values(_values, _resource) do
      %{}
    end

    # A struct is a map to a guard, but not a map of field to value.
    defp translation_values(%{__struct__: _} = values) do
      {:error, "the translation must be a map of field to value, got: #{inspect(values)}"}
    end

    defp translation_values(values) when is_map(values) do
      case Enum.reject(Map.keys(values), &field_name?/1) do
        [] ->
          {:ok, Map.new(values, fn {field, value} -> {to_string(field), value} end)}

        [field | _rest] ->
          {:error, "#{inspect(field)} is not a field name"}
      end
    end

    defp translation_values(values) do
      {:error, "the translation must be a map of field to value, got: #{inspect(values)}"}
    end

    defp field_name?(field) do
      is_binary(field) or (is_atom(field) and not is_nil(field))
    end
  end
end
