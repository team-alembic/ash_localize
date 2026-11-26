if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Validations.RuntimeLocales do
    @moduledoc """
    Holds a write of the whole translations attribute to a resource's `locales` and
    `default_locale` functions.

    `AshLocalize.Types.Translations` checks a literal `locales` list and a literal
    `default_locale`, but a function needs the changeset or the record, which a type
    does not see. The extension adds this validation to create and update actions when
    either option is a function, so a write that sets the attribute directly is held to
    the same rules as `AshLocalize.Changes.PutTranslation`: each locale must be
    one the `locales` function returns, and none may be the record's default locale.

    """

    use Ash.Resource.Validation

    alias AshLocalize.Translations.RuntimeLocales

    @impl Ash.Resource.Validation
    def init(opts) do
      {:ok, opts}
    end

    @impl Ash.Resource.Validation
    def validate(changeset, _options, _context) do
      container = changeset.resource.__trans__(:container)

      if Ash.Changeset.changing_attribute?(changeset, container) do
        check_translations(changeset, container)
      else
        :ok
      end
    end

    # An atomic write of the attribute comes from the write changes, which make the same
    # checks before building their expression; a literal value is validated here.
    @impl Ash.Resource.Validation
    def atomic(changeset, opts, context) do
      container = changeset.resource.__trans__(:container)

      if Map.has_key?(changeset.attributes, container) do
        validate(changeset, opts, context)
      else
        :ok
      end
    end

    defp check_translations(changeset, container) do
      translations = Ash.Changeset.get_attribute(changeset, container)
      stored = Map.get(changeset.data, container)

      case RuntimeLocales.check(changeset, changed_locales(translations, stored)) do
        :ok -> :ok
        {:error, message} -> {:error, field: container, message: message}
      end
    end

    # Only the locales the write adds or changes are checked, so a row stored before the
    # rules were enforced does not block writes to its other locales.
    defp changed_locales(translations, stored) when is_map(translations) do
      stored = stored_translations(stored)

      for {locale, values} <- translations, Map.fetch(stored, locale) != {:ok, values}, do: locale
    end

    defp changed_locales(_translations, _stored) do
      []
    end

    defp stored_translations(stored) when is_map(stored) and not is_struct(stored) do
      stored
    end

    defp stored_translations(_stored) do
      %{}
    end
  end
end
