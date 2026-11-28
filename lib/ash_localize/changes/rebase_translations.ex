if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Changes.RebaseTranslations do
    @moduledoc """
    A change that moves a record's text to a new default locale.

    The base attributes hold the text of the default locale. When the default changes,
    as it does for a site whose default is the first of a list its administrators can
    reorder, each record is rebased onto the new default:

    * the base value of each translated attribute moves into the translations of the
      old default locale, and

    * the translation of the new default locale moves into the base attribute, and is
      removed from the translations.

    An attribute with no translation in the new default locale keeps its base value, so
    every reader sees what they saw before: the new default's readers fall back to the
    base value, as they did, and the old default's readers now read its translation.

    The new default is the record's default locale as the change leaves it: the
    resource's literal `default_locale`, or what its `default_locale` function returns
    for the record. Change that first, then rebase, so the function already answers the
    new default. The old default locale is the change's argument. Rebasing onto the
    locale a record is already based on changes nothing.

    Locales are compared as CLDR locale ids, so `"en-US"`, `"en_US"` and `:en` are all
    the default locale `:en`. The translations are written through
    `AshLocalize.Types.Translations` and the extension's runtime checks, so the old
    default must be one of the record's locales.

        update :rebase_translations do
          argument :from, :string, allow_nil?: false
          change AshLocalize.Changes.RebaseTranslations
          require_atomic? false
        end

    The change runs in Elixir, so the action needs `require_atomic? false`. To rebase
    every record of a site, run the action as a bulk update with the `:stream`
    strategy:

        Ash.bulk_update!(MyApp.Media, :rebase_translations, %{from: "en"},
          tenant: site_id,
          strategy: [:stream]
        )

    ## Options

      * `:from` — the name of the argument holding the old default locale. Defaults to
        `:from`.

    """

    use Ash.Resource.Change

    alias AshLocalize.Translations.RuntimeLocales
    alias AshLocalize.Types.Translations

    @default_opts [from: :from]

    @impl Ash.Resource.Change
    def init(opts) do
      opts = Keyword.merge(@default_opts, opts)

      if is_atom(opts[:from]) do
        {:ok, opts}
      else
        {:error, "#{inspect(__MODULE__)} takes an argument name as the :from option"}
      end
    end

    @impl Ash.Resource.Change
    def change(changeset, opts, _context) do
      case rebased_attributes(changeset, opts[:from]) do
        {:ok, attributes} ->
          Ash.Changeset.change_attributes(changeset, attributes)

        {:error, message} ->
          Ash.Changeset.add_error(changeset, field: opts[:from], message: message)
      end
    end

    @impl Ash.Resource.Change
    def atomic(_changeset, _opts, _context) do
      {:not_atomic, "#{inspect(__MODULE__)} moves text between attributes in Elixir"}
    end

    defp rebased_attributes(changeset, argument) do
      with {:ok, from} <- Translations.locale_id(Ash.Changeset.get_argument(changeset, argument)),
           {:ok, to} <- new_default_locale(changeset) do
        {:ok, rebase(changeset, from, to)}
      end
    end

    defp new_default_locale(changeset) do
      case RuntimeLocales.default_locale(changeset) do
        nil -> {:error, "the record has no default locale to rebase onto"}
        locale_id -> {:ok, locale_id}
      end
    end

    defp rebase(_changeset, locale_id, locale_id) do
      %{}
    end

    defp rebase(changeset, from, to) do
      resource = changeset.resource
      container = resource.__trans__(:container)
      fields = resource.__trans__(:fields)
      current = Ash.Changeset.get_attribute(changeset, container) || %{}
      incoming = field_values(Translations.fetch_locale(current, to))
      outgoing = base_values(changeset, fields)

      translations =
        current
        |> Translations.delete_locale(to)
        |> put_outgoing(current, from, outgoing)

      fields
      |> Enum.flat_map(&incoming_value(&1, incoming))
      |> Map.new()
      |> Map.put(container, translations)
    end

    # The base values, by field name as the translations store it. A field with no
    # base value has nothing to move.
    defp base_values(changeset, fields) do
      for field <- fields,
          value = Ash.Changeset.get_attribute(changeset, field),
          not is_nil(value),
          into: %{},
          do: {Atom.to_string(field), value}
    end

    defp field_values(values) when is_map(values) and not is_struct(values) do
      values
    end

    defp field_values(_values) do
      %{}
    end

    # The old default's base values are its text, so they replace whatever its
    # translations held.
    defp put_outgoing(translations, _current, _from, outgoing) when map_size(outgoing) == 0 do
      translations
    end

    defp put_outgoing(translations, current, from, outgoing) do
      stored = field_values(Translations.fetch_locale(current, from))
      Translations.put_locale_values(translations, from, Map.merge(stored, outgoing))
    end

    defp incoming_value(field, incoming) do
      case Map.fetch(incoming, Atom.to_string(field)) do
        {:ok, value} when not is_nil(value) -> [{field, value}]
        _missing -> []
      end
    end
  end
end
