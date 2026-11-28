defmodule AshLocalize.Validations.ValidLocale do
  @moduledoc """
  Validates that a string attribute holds a CLDR-recognised locale.

  Use this when you want to keep an attribute as a plain `:string` — for compatibility,
  or to avoid the canonicalising cast — but still reject values Localize does not
  recognise. When you want validation *and* a typed, canonicalised value, use the
  `AshLocalize.Types.Locale` type instead.

      validations do
        validate {AshLocalize.Validations.ValidLocale, attribute: :preferred_locale}
      end

  ## Options

    * `:attribute` (required) — the atom name of the attribute to validate.

  A `nil` value passes; pair this with `allow_nil?: false` on the attribute if the
  value is required.

  The validation checks against CLDR data in Elixir, which an atomic update allows
  whenever the new value is known in Elixir: a literal value is checked before the
  update runs, and an attribute the update leaves alone passes, as it was checked when
  it was written. A new value the database computes, such as `expr(other_column)`,
  cannot be checked, so that update is not atomic and needs `require_atomic? false`.
  """

  use Ash.Resource.Validation

  alias AshLocalize.Types.Locale
  alias AshLocalize.Validations.CldrValue

  @impl true
  def init(opts) do
    case opts[:attribute] do
      attribute when is_atom(attribute) and not is_nil(attribute) ->
        {:ok, opts}

      _other ->
        {:error, "#{inspect(__MODULE__)} requires an `:attribute` option (an atom)"}
    end
  end

  @impl true
  def validate(changeset, opts, _context) do
    attribute = opts[:attribute]

    changeset
    |> Ash.Changeset.get_attribute(attribute)
    |> CldrValue.value(&check(&1, attribute))
  end

  @impl true
  def atomic(changeset, opts, _context) do
    attribute = opts[:attribute]
    CldrValue.atomic(changeset, attribute, "locale", &check(&1, attribute))
  end

  defp check(value, attribute) do
    case Locale.cast_input(value, []) do
      {:ok, _canonical} -> :ok
      _error -> {:error, field: attribute, message: "is not a valid locale"}
    end
  end
end
