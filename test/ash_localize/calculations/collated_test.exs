defmodule AshLocalize.Calculations.CollatedTest do
  use ExUnit.Case, async: true

  require Ash.Query

  alias AshLocalize.Test.{EtsWord, Repo, Word}
  alias Ecto.Adapters.SQL.Sandbox

  @words ["Zebra", "Öl", "Ofen", "Äpfel", "Apfel", "Bär"]

  defp sorted(query) do
    query
    |> Ash.read!()
    |> Enum.map(& &1.name)
  end

  describe "on AshPostgres" do
    @describetag :postgres

    setup tags do
      owner = Sandbox.start_owner!(Repo, shared: not tags[:async])
      on_exit(fn -> Sandbox.stop_owner(owner) end)

      Enum.each(@words, &Ash.create!(Word, %{name: &1}))
      :ok
    end

    defp sorted_by(locale) do
      Word
      |> Ash.Query.sort(collated_name: {%{locale: locale}, :asc})
      |> sorted()
    end

    test "sorts by the ICU collation of the locale argument" do
      assert sorted_by("de") == ["Apfel", "Äpfel", "Bär", "Ofen", "Öl", "Zebra"]
      assert sorted_by("sv") == ["Apfel", "Bär", "Ofen", "Zebra", "Äpfel", "Öl"]
      assert sorted_by("sv-FI") == sorted_by("sv")
    end

    test "takes the query's :locale context when no argument is given" do
      names =
        Word
        |> Ash.Query.set_context(%{locale: "sv"})
        |> Ash.Query.sort(:collated_name)
        |> sorted()

      assert names == sorted_by("sv")
    end

    test "takes the application default, not the process locale, when there is neither" do
      {:ok, _locale} = Localize.put_locale(:sv)

      names =
        Word
        |> Ash.Query.sort(:collated_name)
        |> sorted()

      assert names == sorted_by("en")
    end

    test "compares by the collation in a filter" do
      names =
        Word
        |> Ash.Query.filter(collated_name(locale: "sv") > "Z")
        |> sorted()
        |> Enum.sort()

      assert names == ["Zebra", "Äpfel", "Öl"]
    end

    test "fails the query for a locale that is not valid" do
      assert {:error, error} =
               Word
               |> Ash.Query.sort(collated_name: {%{locale: "xx"}, :asc})
               |> Ash.read()

      assert Exception.message(error) =~ "the locale of collate/2 is not valid"
    end
  end

  describe "on another data layer" do
    # Ash does not tell a calculation its data layer, so the SQL reads as nil there,
    # as the module documentation says.
    test "reads as nil, since the calculation is written in SQL" do
      Ash.create!(EtsWord, %{name: "Apfel"})

      assert [%{collated_name: nil}] =
               EtsWord
               |> Ash.Query.load(collated_name: %{locale: "sv"})
               |> Ash.read!()
    end
  end
end
