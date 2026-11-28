defmodule AshLocalize.Calculations.FormatMessageTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Calculations.FormatMessage
  alias AshLocalize.Test.Profile

  defp create(attributes) do
    Profile
    |> Ash.Changeset.for_create(:create, attributes)
    |> Ash.create!()
  end

  defp formatted(profile, arguments \\ %{}, options \\ []) do
    profile
    |> Ash.load!([formatted_greeting: arguments], options)
    |> Map.fetch!(:formatted_greeting)
  end

  describe "init/1" do
    test "requires a :field" do
      assert {:error, _} = FormatMessage.init([])
    end

    test "takes :bindings as a keyword list of name to field" do
      assert {:ok, _} = FormatMessage.init(field: :greeting, bindings: [name: :author_name])
      assert {:error, _} = FormatMessage.init(field: :greeting, bindings: %{"name" => "x"})
      assert {:error, _} = FormatMessage.init(field: :greeting, bidi: :sometimes)
    end
  end

  describe "formatting" do
    test "binds a variable from the record's field, formatted in the locale" do
      profile =
        create(%{greeting: "Price {$price :number}", price: Decimal.new("1234.5")})

      assert formatted(profile, %{locale: "en"}) == "Price 1,234.5"
      assert formatted(profile, %{locale: "de"}) == "Price 1.234,5"
    end

    test "binds a variable from the bindings argument, which takes precedence" do
      profile = create(%{greeting: "Hello {$name}, {$price}", price: Decimal.new("2")})

      assert formatted(profile, %{bindings: %{name: "Ana", price: "two"}}) == "Hello Ana, two"
      assert formatted(profile, %{bindings: %{"name" => "Ana"}}) == "Hello Ana, 2"
    end

    test "takes the locale from the query context, not the process locale" do
      profile = create(%{greeting: "{$price :number}", price: Decimal.new("1234.5")})
      Localize.put_locale(:de)

      assert formatted(profile) == "1,234.5"
      assert formatted(profile, %{}, context: %{locale: "de"}) == "1.234,5"
    end

    test "is nil for a nil message, or one that cannot be formatted" do
      assert formatted(create(%{})) == nil

      # A variable no binding supplies.
      assert formatted(create(%{greeting: "Hello {$name}"})) == nil
    end
  end
end
