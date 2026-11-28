if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations.Jsonb do
    @moduledoc false

    # The atomic expressions of the write changes. Ash has no map merge that every data
    # layer can run, so the changes are atomic only on AshPostgres, where the
    # translations attribute is a `jsonb` column. The values merged in are cast in
    # Elixir before an expression is built, so only validated values reach the
    # database.

    import Ash.Expr

    @doc """
    Returns whether the resource is on AshPostgres, where the changes run atomically.
    """
    @spec postgres?(Ash.Resource.t()) :: boolean()
    def postgres?(resource) do
      Ash.DataLayer.data_layer(resource) == AshPostgres.DataLayer
    end

    @doc """
    Returns an expression that removes a locale from the translations attribute.
    """
    @spec remove_locale(atom(), String.t()) :: Ash.Expr.t()
    def remove_locale(container, locale_id) do
      expr(fragment("COALESCE(?, '{}'::jsonb) - ?::text", ^ref(container), ^locale_id))
    end

    @doc """
    Returns an expression that merges values into one locale of the translations
    attribute.

    The locale's stored object, keeping only the translatable fields, is merged with
    the values given, less the fields removed. A locale left with no fields is removed,
    as the type removes it on a write.
    """
    # Ash takes only a string literal as fragment SQL.
    @spec merge_locale(atom(), String.t(), map(), [String.t()], [String.t()]) :: Ash.Expr.t()
    def merge_locale(container, locale_id, values, removed_fields, fields) do
      column = ref(container)

      expr(
        fragment(
          """
          CASE WHEN (((SELECT COALESCE(jsonb_object_agg(key, value), '{}'::jsonb) \
          FROM jsonb_each(COALESCE(? -> ?::text, '{}'::jsonb)) WHERE key = ANY(?::text[])) \
          || ?::jsonb) - ?::text[]) = '{}'::jsonb \
          THEN COALESCE(?, '{}'::jsonb) - ?::text \
          ELSE jsonb_set(COALESCE(?, '{}'::jsonb), ARRAY[?::text], \
          ((SELECT COALESCE(jsonb_object_agg(key, value), '{}'::jsonb) \
          FROM jsonb_each(COALESCE(? -> ?::text, '{}'::jsonb)) WHERE key = ANY(?::text[])) \
          || ?::jsonb) - ?::text[]) \
          END\
          """,
          ^column,
          ^locale_id,
          ^fields,
          ^values,
          ^removed_fields,
          ^column,
          ^locale_id,
          ^column,
          ^locale_id,
          ^column,
          ^locale_id,
          ^fields,
          ^values,
          ^removed_fields
        )
      )
    end
  end
end
