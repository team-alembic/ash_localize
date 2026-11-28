defmodule AshLocalize.Validations.CldrValue do
  @moduledoc false

  # The atomic path shared by the validations that check an attribute against CLDR
  # data. CLDR data is not in the database, so an atomic update is checked in Elixir
  # whenever the new value is known there: a literal, whether Ash holds it as an
  # attribute change or as an atomic. Only a value that is an expression, computed by
  # the database, cannot be checked, and makes the action not atomic. An attribute the
  # action does not change was checked when it was written, and passes.

  @typedoc "Checks a non-nil value, as `validate/3` does."
  @type check :: (term() -> :ok | {:error, keyword()})

  @doc """
  Validates `attribute` of an atomic changeset with `check`. Returns `:ok`,
  `{:error, keyword}` or `{:not_atomic, reason}`.
  """
  @spec atomic(Ash.Changeset.t(), atom(), String.t(), check()) ::
          :ok | {:error, keyword()} | {:not_atomic, String.t()}
  def atomic(changeset, attribute, what, check) do
    case Keyword.fetch(changeset.atomics, attribute) do
      {:ok, value} -> atomic_value(value, what, check)
      :error -> attribute_value(changeset, attribute, check)
    end
  end

  @doc """
  Validates a value with `check`, passing `nil`.
  """
  @spec value(term(), check()) :: :ok | {:error, keyword()}
  def value(nil, _check) do
    :ok
  end

  def value(value, check) do
    check.(value)
  end

  defp atomic_value(value, what, check) do
    if Ash.Expr.expr?(value) do
      {:not_atomic,
       "AshLocalize #{what} validation checks against CLDR data in Elixir, " <>
         "so it cannot check a value the database computes"}
    else
      value(value, check)
    end
  end

  defp attribute_value(changeset, attribute, check) do
    case Map.fetch(changeset.attributes, attribute) do
      {:ok, value} -> value(value, check)
      :error -> :ok
    end
  end
end
