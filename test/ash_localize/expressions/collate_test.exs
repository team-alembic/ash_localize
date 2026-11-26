defmodule AshLocalize.Expressions.CollateTest do
  use ExUnit.Case, async: true

  @moduletag :postgres

  doctest AshLocalize.Expressions.Collate

  require Ash.Query
  require Ash.Sort

  alias AshLocalize.Test.{EtsWord, Repo, Word}
  alias Ecto.Adapters.SQL.Sandbox

  @words ["Zebra", "Öl", "Ofen", "Äpfel", "Apfel", "Bär"]

  setup tags do
    owner = Sandbox.start_owner!(Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)

    Enum.each(@words, &Ash.create!(Word, %{name: &1}))
    :ok
  end

  defp sorted(locale) do
    Word
    |> Ash.Query.sort([{Ash.Sort.expr_sort(collate(name, ^locale), :string), :asc}])
    |> Ash.read!()
    |> Enum.map(& &1.name)
  end

  test "sorts by the ICU collation of a locale" do
    assert sorted("de") == ["Apfel", "Äpfel", "Bär", "Ofen", "Öl", "Zebra"]
    assert sorted("sv") == ["Apfel", "Bär", "Ofen", "Zebra", "Äpfel", "Öl"]
  end

  test "resolves a locale to the nearest collation PostgreSQL has" do
    assert sorted("de-AT") == sorted("de")
    assert sorted(:sv) == sorted("sv")

    {:ok, swedish} = Localize.validate_locale("sv-FI")
    assert sorted(swedish) == sorted("sv")
  end

  test "takes the current locale as a pinned value" do
    {:ok, _locale} = Localize.put_locale(:sv)

    names =
      Word
      |> Ash.Query.sort([
        {Ash.Sort.expr_sort(collate(name, ^Localize.get_locale()), :string), :asc}
      ])
      |> Ash.read!()
      |> Enum.map(& &1.name)

    assert names == sorted("sv")
  end

  test "compares by the collation in a filter" do
    after_z = fn locale ->
      Word
      |> Ash.Query.filter(collate(name, ^locale) > "Z")
      |> Ash.read!()
      |> Enum.map(& &1.name)
      |> Enum.sort()
    end

    assert after_z.("sv") == ["Zebra", "Äpfel", "Öl"]
    assert after_z.("de") == ["Zebra"]
  end

  test "returns an error, never raises, for a locale that is not valid" do
    query =
      Ash.Query.sort(Word, [{Ash.Sort.expr_sort(collate(name, "not a locale!"), :string), :asc}])

    assert {:error, error} = Ash.read(query)
    assert Exception.message(error) =~ "is not valid"
  end

  test "returns an error for a locale holding a double quote" do
    locale = ~s|de" COLLATE "C|

    query =
      Ash.Query.sort(Word, [{Ash.Sort.expr_sort(collate(name, ^locale), :string), :asc}])

    assert {:error, error} = Ash.read(query)
    assert Exception.message(error) =~ "is not valid"
  end

  test "returns an error for a locale that is a reference" do
    query = Ash.Query.sort(Word, [{Ash.Sort.expr_sort(collate(name, name), :string), :asc}])

    assert {:error, error} = Ash.read(query)
    assert Exception.message(error) =~ "must be a value"
  end

  test "makes the query fail on a data layer other than AshPostgres" do
    Ash.create!(EtsWord, %{name: "Öl"})
    query = Ash.Query.sort(EtsWord, [{Ash.Sort.expr_sort(collate(name, "de"), :string), :asc}])

    assert {:error, error} = Ash.read(query)
    assert Exception.message(error) =~ "AshPostgres alone"
  end
end
