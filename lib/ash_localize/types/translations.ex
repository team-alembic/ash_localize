if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Types.Translations do
    @moduledoc """
    The Ash type of a resource's translations attribute.

    A value is a map of locale to a map of field to translated value, stored as a
    `jsonb` map by AshPostgres, in the shape `Localize.Translate.Store.Embedded` reads:

        %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo"}}

    Casting input validates what a plain map cannot:

    * Each locale key is validated with `Localize.Translate.locale_id/1` and stored as its
      CLDR locale id, so `"fr_CA"`, `:"fr-CA"` and `"fr-CA"` all become `"fr-CA"`. A
      language CLDR has no data for is refused, since every such language would share
      the root key `"und"`.

    * Each field key must name a translatable field. Keys are matched as strings, so no
      key ever becomes an atom.

    * Each value is cast with its base attribute's type and constraints, so a translated
      name is held to the same maximum length as the name itself.

    * A `nil` or empty value is dropped, so the base value shows through, and a locale
      left with no values is dropped.

    * A literal default locale is refused, because the base attributes hold that
      language. A default locale given as a function is known only per record, so the
      extension's changes check it.

    The extension sets the constraints from the `translations` section; they are not
    usually written by hand.

    """

    use Ash.Type

    defmodule Changed do
      @moduledoc false

      # A change's new value, split into the entries it changes, keyed as given, and the
      # entries it leaves as they were stored, keyed by CLDR locale id. Built by
      # `prepare_change/3` and read only by `cast_input/2`.
      defstruct translations: %{}, kept: %{}

      @type t :: %__MODULE__{translations: map(), kept: %{atom() => map()}}
    end

    @constraints [
      fields: [
        type: :keyword_list,
        required: true,
        doc:
          "The translatable fields, each given as `field: [type: type, constraints: constraints]` " <>
            "with its base attribute's type and constraints."
      ],
      default_locale: [
        type: :any,
        default: nil,
        doc: "A literal default locale, whose translations are refused, or `nil`."
      ],
      locales: [
        type: :any,
        default: nil,
        doc: "A literal list of the locales a value may hold, or `nil` for any valid locale."
      ]
    ]

    @impl Ash.Type
    def constraints do
      @constraints
    end

    @impl Ash.Type
    def storage_type(_constraints) do
      :map
    end

    # Expression functions that take a map, such as `get_path/2`, accept the attribute,
    # which is how the calculations read one translation.
    @impl Ash.Type
    def acts_as(_constraints) do
      :map
    end

    @impl Ash.Type
    def matches_type?(value, _constraints) do
      is_map(value)
    end

    # A stored value is trusted as written: it was cast on its way in, and a read must
    # not fail on a row written before a constraint changed. Each translated value is
    # read back with its field's type, as `jsonb` holds a decimal or a date as a string;
    # one that does not cast is kept as stored. A stored value that is not a map holds no
    # translations.
    @impl Ash.Type
    def cast_stored(nil, _constraints) do
      {:ok, nil}
    end

    def cast_stored(%{__struct__: _} = _value, _constraints) do
      {:ok, nil}
    end

    def cast_stored(value, constraints) when is_map(value) do
      {:ok, map_values(value, constraints, &Ash.Type.cast_from_embedded/3)}
    end

    def cast_stored(_value, _constraints) do
      {:ok, nil}
    end

    # Each translated value is written in its type's embedded form, the form
    # `cast_stored/2` reads back.
    @impl Ash.Type
    def dump_to_native(nil, _constraints) do
      {:ok, nil}
    end

    def dump_to_native(%{__struct__: _} = _value, _constraints) do
      :error
    end

    def dump_to_native(value, constraints) when is_map(value) do
      {:ok, map_values(value, constraints, &Ash.Type.dump_to_embedded/3)}
    end

    def dump_to_native(_value, _constraints) do
      :error
    end

    defp map_values(translations, constraints, convert) do
      fields = field_types(constraints)

      Map.new(translations, fn {locale, values} ->
        {locale, convert_locale_values(values, fields, convert)}
      end)
    end

    defp convert_locale_values(%{__struct__: _} = values, _fields, _convert) do
      values
    end

    defp convert_locale_values(values, fields, convert) when is_map(values) do
      Map.new(values, fn {field, value} ->
        {field, convert_value(value, Map.get(fields, to_string(field)), convert)}
      end)
    end

    defp convert_locale_values(values, _fields, _convert) do
      values
    end

    defp convert_value(value, nil, _convert) do
      value
    end

    defp convert_value(value, {type, constraints}, convert) do
      case convert.(type, value, constraints) do
        {:ok, converted} -> converted
        _error -> value
      end
    end

    # The translatable fields' types and constraints, keyed by the field name as stored.
    defp field_types(constraints) do
      constraints
      |> Keyword.get(:fields, [])
      |> Map.new(fn {name, spec} ->
        type = Ash.Type.get_type(Keyword.get(spec, :type, :string))
        {Atom.to_string(name), {type, Keyword.get(spec, :constraints, [])}}
      end)
    end

    # An expression comes from the write changes, which cast the values they merge in
    # Elixir before building it; a literal is cast as input is.
    @impl Ash.Type
    def cast_atomic(new_value, constraints) do
      if Ash.Expr.expr?(new_value) do
        {:atomic, new_value}
      else
        atomic_literal(cast_input(new_value, constraints))
      end
    end

    defp atomic_literal({:ok, value}) do
      {:atomic, value}
    end

    defp atomic_literal(error) do
      error
    end

    # A change re-casts the whole map, so the locales it leaves exactly as they were
    # stored are marked here and kept as they are: a row stored before a constraint, a
    # field or the locales changed does not block writes to its other locales. Locales
    # are matched by CLDR locale id, so "fr_CA" given for a stored "fr-CA" is the same
    # locale.
    @impl Ash.Type
    def prepare_change(old, new, _constraints)
        when is_map(old) and not is_struct(old) and is_map(new) and not is_struct(new) do
      stored = by_locale_id(old)

      {kept, changed} =
        Enum.reduce(new, {%{}, %{}}, fn entry, split -> split_entry(entry, stored, split) end)

      {:ok, %Changed{translations: changed, kept: kept}}
    end

    def prepare_change(_old, new, _constraints) do
      {:ok, new}
    end

    defp split_entry({locale, values}, stored, {kept, changed}) do
      case unchanged_locale_id(locale, values, stored) do
        {:ok, locale_id} -> {Map.put(kept, locale_id, values), changed}
        _changed -> {kept, Map.put(changed, locale, values)}
      end
    end

    # The CLDR locale id of an entry stored with exactly these values.
    defp unchanged_locale_id(locale, values, stored) do
      with {:ok, locale_id} <- locale_id(locale) do
        unchanged(stored, locale_id, values)
      end
    end

    defp unchanged(stored, locale_id, values) do
      if Map.fetch(stored, locale_id) == {:ok, values} do
        {:ok, locale_id}
      else
        :error
      end
    end

    @impl Ash.Type
    def cast_input(nil, _constraints) do
      {:ok, nil}
    end

    def cast_input(%Changed{translations: changed, kept: kept}, constraints) do
      with {:ok, cast} <- cast_by_locale_id(changed, constraints),
           :ok <- no_overlap(cast, kept) do
        {:ok, stored_form(Map.merge(kept, cast))}
      end
    end

    # A struct is a map to a guard, but not a map of locales.
    def cast_input(%{__struct__: _} = value, _constraints) do
      {:error,
       "translations must be a map of locale to a map of field to value, got: #{inspect(value)}"}
    end

    def cast_input(translations, constraints) when is_map(translations) do
      with {:ok, cast} <- cast_by_locale_id(translations, constraints) do
        {:ok, stored_form(cast)}
      end
    end

    def cast_input(_value, _constraints) do
      {:error, "translations must be a map of locale to a map of field to value"}
    end

    # Casts each locale's values, keyed by CLDR locale id. Every comparison of locales
    # is between those ids.
    defp cast_by_locale_id(translations, constraints) do
      Enum.reduce_while(translations, {:ok, %{}}, &reduce_locale(&1, &2, constraints))
    end

    # The map as stored: each CLDR locale id written as the jsonb key the embedded store
    # and the calculations read.
    defp stored_form(by_locale_id) do
      Map.new(by_locale_id, fn {locale_id, values} -> {stored_key(locale_id), values} end)
    end

    # A changed locale that is also a kept one, such as "fr_CA" beside a stored "fr-CA",
    # is the same locale given twice.
    defp no_overlap(cast, kept) do
      case Enum.find(Map.keys(cast), &Map.has_key?(kept, &1)) do
        nil -> :ok
        locale_id -> {:error, "the locale #{locale_id} is given more than once"}
      end
    end

    defp reduce_locale(entry, {:ok, cast}, constraints) do
      case cast_locale_entry(entry, cast, constraints) do
        {:ok, cast} -> {:cont, {:ok, cast}}
        {:error, _message} = error -> {:halt, error}
      end
    end

    defp cast_locale_entry({locale, values}, cast, constraints) do
      with {:ok, locale_id} <- locale_id(locale),
           :ok <- unique_locale(cast, locale_id),
           {:ok, values} <- cast_locale_values(locale_id, values, constraints) do
        {:ok, put_locale(cast, locale_id, values)}
      end
    end

    @doc false
    # A locale validated to its CLDR locale id, the form every comparison of locales
    # uses. Shared with the write changes.
    @spec locale_id(Localize.Translate.locale() | Localize.LanguageTag.t() | nil) ::
            {:ok, atom()} | {:error, String.t()}
    def locale_id(locale) do
      case Localize.Translate.locale_id(locale) do
        {:ok, locale_id} -> {:ok, locale_id}
        {:error, _exception} -> invalid_locale(locale)
      end
    end

    @doc false
    # The jsonb key a CLDR locale id is stored under. Only for writing a key or naming
    # one in SQL; locales are never compared by it.
    @spec stored_key(atom()) :: String.t()
    def stored_key(locale_id) when is_atom(locale_id) do
      Atom.to_string(locale_id)
    end

    @doc false
    # Casts one locale's values, held to the default locale, the locale list and the
    # fields in the constraints. Shared with the write changes.
    @spec cast_locale_values(atom(), term(), keyword()) :: {:ok, map()} | {:error, String.t()}
    def cast_locale_values(locale_id, values, constraints) do
      with :ok <- allowed_locale(locale_id, constraints) do
        cast_values(values, locale_id, constraints)
      end
    end

    @doc false
    # A stored map indexed by CLDR locale id. An entry whose key is not a valid locale
    # is left out, since no locale can match it.
    @spec by_locale_id(term()) :: %{atom() => term()}
    def by_locale_id(translations) when is_map(translations) and not is_struct(translations) do
      Enum.reduce(translations, %{}, fn {locale, values}, index ->
        index_locale(index, locale, values)
      end)
    end

    def by_locale_id(_translations) do
      %{}
    end

    @doc false
    # The values a stored map holds for a CLDR locale id, or `nil`.
    @spec fetch_locale(term(), atom()) :: term()
    def fetch_locale(translations, locale_id) do
      translations
      |> by_locale_id()
      |> Map.get(locale_id)
    end

    @doc false
    # A stored map without the entries for a CLDR locale id, however their keys are
    # spelled.
    @spec delete_locale(map(), atom()) :: map()
    def delete_locale(translations, locale_id) do
      Map.reject(translations, fn {locale, _values} ->
        Localize.Translate.locale_id(locale) == {:ok, locale_id}
      end)
    end

    @doc false
    # A stored map with a CLDR locale id's entry replaced.
    @spec put_locale_values(map(), atom(), map()) :: map()
    def put_locale_values(translations, locale_id, values) do
      translations
      |> delete_locale(locale_id)
      |> Map.put(stored_key(locale_id), values)
    end

    defp index_locale(index, locale, values) do
      case Localize.Translate.locale_id(locale) do
        {:ok, locale_id} -> Map.put(index, locale_id, values)
        {:error, _exception} -> index
      end
    end

    defp invalid_locale(locale) do
      {:error, "#{inspect(locale)} is not a valid locale"}
    end

    defp allowed_locale(locale_id, constraints) do
      cond do
        locale_id == literal_locale_id(constraints[:default_locale]) ->
          {:error,
           "#{locale_id} is the default locale, whose text belongs in the base attributes"}

        not permitted_locale?(locale_id, constraints[:locales]) ->
          {:error, "#{locale_id} is not one of the locales this resource holds"}

        true ->
          :ok
      end
    end

    defp permitted_locale?(_locale_id, nil) do
      true
    end

    defp permitted_locale?(locale_id, locales) when is_list(locales) do
      Enum.any?(locales, &(literal_locale_id(&1) == locale_id))
    end

    defp permitted_locale?(_locale_id, _locales) do
      true
    end

    # A literal locale from the constraints as a CLDR locale id, or `nil` for a function
    # or a value that is not a valid locale.
    defp literal_locale_id(locale) when is_atom(locale) or is_binary(locale) do
      case locale_id(locale) do
        {:ok, locale_id} -> locale_id
        {:error, _message} -> nil
      end
    end

    defp literal_locale_id(_locale) do
      nil
    end

    defp unique_locale(cast, locale_id) do
      if Map.has_key?(cast, locale_id) do
        {:error, "the locale #{locale_id} is given more than once"}
      else
        :ok
      end
    end

    defp put_locale(cast, _locale_id, values) when map_size(values) == 0 do
      cast
    end

    defp put_locale(cast, locale_id, values) do
      Map.put(cast, locale_id, values)
    end

    defp cast_values(nil, _locale_id, _constraints) do
      {:ok, %{}}
    end

    defp cast_values(%{__struct__: _} = values, locale_id, _constraints) do
      {:error,
       "the translations for #{locale_id} must be a map of field to value, got: #{inspect(values)}"}
    end

    defp cast_values(values, locale_id, constraints) when is_map(values) do
      fields = Keyword.fetch!(constraints, :fields)
      Enum.reduce_while(values, {:ok, %{}}, &reduce_value(&1, &2, locale_id, fields))
    end

    defp cast_values(values, locale_id, _constraints) do
      {:error,
       "the translations for #{locale_id} must be a map of field to value, got: #{inspect(values)}"}
    end

    defp reduce_value({field, value}, {:ok, cast}, locale_id, fields) do
      case cast_value(field, value, locale_id, fields) do
        {:ok, nil} -> {:cont, {:ok, cast}}
        {:ok, {name, value}} -> {:cont, {:ok, Map.put(cast, name, value)}}
        {:error, _message} = error -> {:halt, error}
      end
    end

    defp cast_value(field, value, locale_id, fields) do
      case field_spec(field, fields) do
        {:ok, name, spec} -> cast_field_value(name, value, locale_id, spec)
        :error -> {:error, "#{inspect(field)} is not a translatable field"}
      end
    end

    # A field key is matched against the translatable fields as a string, so a key from
    # user input never becomes an atom.
    defp field_spec(field, fields) when is_atom(field) or is_binary(field) do
      key = to_string(field)

      case Enum.find(fields, fn {name, _spec} -> Atom.to_string(name) == key end) do
        {name, spec} -> {:ok, Atom.to_string(name), spec}
        nil -> :error
      end
    end

    defp field_spec(_field, _fields) do
      :error
    end

    defp cast_field_value(_name, value, _locale_id, _spec) when value in [nil, ""] do
      {:ok, nil}
    end

    defp cast_field_value(name, value, locale_id, spec) do
      type = Ash.Type.get_type(Keyword.get(spec, :type, :string))
      constraints = Keyword.get(spec, :constraints, [])

      result =
        with {:ok, value} <- Ash.Type.cast_input(type, value, constraints),
             {:ok, value} <- Ash.Type.apply_constraints(type, value, constraints) do
          present_value(name, value)
        end

      field_error(result, name, locale_id)
    end

    defp present_value(_name, value) when value in [nil, ""] do
      {:ok, nil}
    end

    defp present_value(name, value) do
      {:ok, {name, value}}
    end

    defp field_error({:ok, _result} = ok, _name, _locale_id) do
      ok
    end

    defp field_error(error, name, locale_id) do
      {:error, "#{name} for #{locale_id} is not valid: #{error_message(error)}"}
    end

    defp error_message({:error, message}) when is_binary(message) do
      message
    end

    defp error_message({:error, details}) when is_list(details) do
      details
      |> error_details()
      |> Enum.map_join(", ", &detail_message/1)
    end

    defp error_message(_error) do
      "is invalid"
    end

    # A constraint reports its failure as one keyword list, or as a list of them.
    defp error_details(details) do
      if Keyword.keyword?(details) do
        [details]
      else
        details
      end
    end

    defp detail_message(detail) when is_binary(detail) do
      detail
    end

    defp detail_message([_ | _] = detail) do
      if Keyword.keyword?(detail) do
        interpolate(detail)
      else
        "is invalid"
      end
    end

    defp detail_message(_detail) do
      "is invalid"
    end

    # The message names the constraint's values as `%{name}` placeholders.
    defp interpolate(detail) do
      message =
        detail
        |> Keyword.get(:message, "is invalid")
        |> placeholder_value()

      Enum.reduce(detail, message, fn {key, value}, message ->
        String.replace(message, "%{#{key}}", placeholder_value(value))
      end)
    end

    defp placeholder_value(value) when is_binary(value) or is_number(value) or is_atom(value) do
      to_string(value)
    end

    defp placeholder_value(value) do
      inspect(value)
    end
  end
end
