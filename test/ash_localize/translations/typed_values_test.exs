defmodule AshLocalize.Translations.TypedValuesTest do
  use AshLocalize.Test.DataCase, async: true

  require Ash.Query

  alias AshLocalize.Test.{PgTypedItem, TypedItem}

  @resources [TypedItem, PgTypedItem]

  defp create(resource) do
    resource
    |> Ash.Changeset.for_create(:create, %{
      name: "Item",
      active: true,
      rank: 5,
      price: Decimal.new("10.00"),
      released: ~D[2020-01-01],
      translations: %{
        "fr" => %{"active" => false, "rank" => 0, "price" => "2.5", "released" => "2021-02-02"}
      }
    })
    |> Ash.create!()
  end

  defp load(resource, field, locale) do
    resource
    |> Ash.Query.load([{field, %{locale: locale}}])
    |> Ash.read_one!()
    |> Map.fetch!(field)
  end

  describe "false and 0 are values, not missing" do
    test "the calculation reads them on every data layer" do
      for resource <- @resources do
        create(resource)

        assert load(resource, :translated_active, "fr-CA") == false, inspect(resource)
        assert load(resource, :translated_rank, "fr") == 0, inspect(resource)
        assert load(resource, :translated_active, "es") == true, inspect(resource)
        assert load(resource, :translated_rank, "en") == 5, inspect(resource)
      end
    end

    test "the calculation agrees with Localize.Translate.translate/3" do
      for resource <- @resources,
          locale <- ["fr", "fr-CA", "es", "en"],
          field <- [:active, :rank] do
        record = Ash.read_one!(resource) || create(resource)
        calculation = String.to_existing_atom("translated_#{field}")

        assert load(resource, calculation, locale) ==
                 Localize.Translate.translate(record, field, locale),
               "#{inspect(resource)} #{field} in #{locale}"
      end
    end

    test "a stored decimal or date reads back as its type in memory and in the calculation" do
      for resource <- @resources do
        create(resource)
        record = Ash.read_one!(resource)

        assert Decimal.equal?(
                 Localize.Translate.translate(record, :price, "fr"),
                 Decimal.new("2.5")
               ),
               inspect(resource)

        assert Localize.Translate.translate(record, :released, "fr") == ~D[2021-02-02],
               inspect(resource)

        assert Decimal.equal?(load(resource, :translated_price, "fr"), Decimal.new("2.5")),
               inspect(resource)

        assert load(resource, :translated_released, "fr") == ~D[2021-02-02], inspect(resource)
      end
    end

    test "a filter on a false translation matches" do
      for resource <- @resources do
        create(resource)

        matched =
          resource
          |> Ash.Query.filter(translated_active(locale: "fr") == false)
          |> Ash.read!()

        assert length(matched) == 1, inspect(resource)
      end
    end
  end
end
