if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Changes.RemoveTranslation do
    @moduledoc """
    A change that removes every translation of one locale and keeps the other locales.

    The action takes the locale as an argument. Removing a locale that has no
    translations leaves the record as it is.

        update :remove_translation do
          argument :locale, :string, allow_nil?: false
          change AshLocalize.Changes.RemoveTranslation
        end

    On AshPostgres the change runs atomically, removing the locale in the database.
    Ash has no map operation every data layer can run, so on any other data layer the
    action needs `require_atomic? false`.

    ## Options

      * `:locale` — the name of the argument holding the locale. Defaults to `:locale`.

    """

    use Ash.Resource.Change

    alias Ash.Error.Changes.InvalidArgument
    alias AshLocalize.Translations.Jsonb
    alias AshLocalize.Types.Translations

    @impl Ash.Resource.Change
    def init(opts) do
      opts = Keyword.merge([locale: :locale], opts)

      if is_atom(opts[:locale]) do
        {:ok, opts}
      else
        {:error, "#{inspect(__MODULE__)} takes an argument name as the :locale option"}
      end
    end

    @impl Ash.Resource.Change
    def change(changeset, opts, _context) do
      locale = Ash.Changeset.get_argument(changeset, opts[:locale])
      container = changeset.resource.__trans__(:container)

      case Translations.locale_id(locale) do
        {:ok, locale_id} ->
          current = Ash.Changeset.get_attribute(changeset, container) || %{}
          remaining = Translations.delete_locale(current, locale_id)
          Ash.Changeset.change_attribute(changeset, container, remaining)

        {:error, message} ->
          Ash.Changeset.add_error(changeset, field: opts[:locale], message: message)
      end
    end

    # On AshPostgres the locale is removed in the database; elsewhere there is no map
    # operation every data layer can run, so the change runs in Elixir.
    @impl Ash.Resource.Change
    def atomic(changeset, opts, _context) do
      if Jsonb.postgres?(changeset.resource) do
        atomic_removal(changeset, opts)
      else
        {:not_atomic,
         "#{inspect(__MODULE__)} removes translations atomically only on AshPostgres"}
      end
    end

    defp atomic_removal(changeset, opts) do
      locale = Ash.Changeset.get_argument(changeset, opts[:locale])
      container = changeset.resource.__trans__(:container)

      case Translations.locale_id(locale) do
        {:ok, locale_id} ->
          key = Translations.stored_key(locale_id)
          {:atomic, %{container => Jsonb.remove_locale(container, key)}}

        {:error, message} ->
          {:error, InvalidArgument.exception(field: opts[:locale], message: message)}
      end
    end
  end
end
