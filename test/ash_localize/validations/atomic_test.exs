defmodule AshLocalize.Validations.AtomicTest do
  # The CLDR validations on an atomic update: Profile's default update action requires
  # an atomic update, as Ash's default does.
  use ExUnit.Case, async: true

  require Ash.Expr

  alias AshLocalize.Test.Profile

  @attributes [
    {:raw_locale, "fr-CA", "!!!", "is not a valid locale"},
    {:raw_territory, "AU", "ZZZZ", "is not a valid territory"},
    {:raw_currency, "AUD", "XYZQ", "is not a valid currency code"}
  ]

  defp create do
    Profile
    |> Ash.Changeset.for_create(:create, %{})
    |> Ash.create!()
  end

  defp update(profile, input) do
    profile
    |> Ash.Changeset.for_update(:update, input)
    |> Ash.update()
  end

  test "an atomic update checks a literal value before it runs" do
    for {attribute, valid, invalid, message} <- @attributes do
      profile = create()

      assert {:ok, updated} = update(profile, %{attribute => valid})
      assert Map.fetch!(updated, attribute) == valid

      assert {:error, error} = update(profile, %{attribute => invalid})
      assert Exception.message(error) =~ message
    end
  end

  test "an atomic update that leaves the attribute alone passes" do
    profile = create()

    assert {:ok, _updated} = update(profile, %{price: Decimal.new("1.5")})
  end

  defp atomic_bulk_update(profile, input, options \\ []) do
    Profile
    |> Ash.Query.filter_input(%{id: %{eq: profile.id}})
    |> Ash.bulk_update(:update, input, [strategy: [:atomic], return_errors?: true] ++ options)
  end

  test "an atomic bulk update checks a literal value" do
    for {attribute, valid, invalid, message} <- @attributes do
      profile = create()

      assert %Ash.BulkResult{status: :success} =
               atomic_bulk_update(profile, %{attribute => valid})

      assert Map.fetch!(Ash.get!(Profile, profile.id), attribute) == valid

      assert %Ash.BulkResult{status: :error, errors: [error | _]} =
               atomic_bulk_update(profile, %{attribute => invalid})

      assert Exception.message(error) =~ message
    end
  end

  test "an atomic bulk update that leaves the attribute alone passes" do
    assert %Ash.BulkResult{status: :success} =
             atomic_bulk_update(create(), %{price: Decimal.new("1.5")})
  end

  # Ash applies a bulk update's `:atomic_update` option after the validations run, so
  # the validations are given a changeset holding such a value directly.
  test "a value the database computes cannot be checked, so the update is not atomic" do
    validations = [
      raw_locale: AshLocalize.Validations.ValidLocale,
      raw_territory: AshLocalize.Validations.ValidTerritory,
      raw_currency: AshLocalize.Validations.ValidCurrencyCode
    ]

    for {attribute, validation} <- validations do
      changeset =
        Profile
        |> Ash.Changeset.fully_atomic_changeset(:update, %{})
        |> Ash.Changeset.atomic_update(attribute, Ash.Expr.expr(raw_currency))

      assert {:not_atomic, reason} = validation.atomic(changeset, [attribute: attribute], %{})
      assert reason =~ "cannot check a value the database computes"
    end
  end
end
