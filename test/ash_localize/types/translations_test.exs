defmodule AshLocalize.Types.TranslationsTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Types.Translations
  alias AshLocalize.Types.Translations.Changed

  require Ash.Expr

  @fields [
    name: [type: :string, constraints: [max_length: 10]],
    description: [type: :string, constraints: []]
  ]

  # A stored map with a key written outside Ash, spelled as the type would not write it,
  # and one that is not a locale.
  @stored %{"fr_CA" => %{"name" => "Photo"}, "es" => %{"name" => "Foto"}, "xx-" => %{}}

  defp cast(value, options \\ []) do
    constraints = Keyword.merge([fields: @fields], options)
    {:ok, constraints} = Ash.Type.init(Translations, constraints)
    Ash.Type.cast_input(Translations, value, constraints)
  end

  describe "cast_input/2 locales" do
    test "stores each locale under its CLDR locale id" do
      assert cast(%{"fr_CA" => %{"name" => "Photo"}, :es => %{"name" => "Foto"}}) ==
               {:ok, %{"fr-CA" => %{"name" => "Photo"}, "es" => %{"name" => "Foto"}}}
    end

    test "refuses a locale that is not valid" do
      for locale <- [nil, "", :"", 42, "not a locale", {:es}] do
        assert {:error, message} = cast(%{locale => %{"name" => "x"}}), inspect(locale)
        assert message =~ "not a valid locale"
      end
    end

    test "refuses a language CLDR has no data for, which would share the und key" do
      for locale <- ["tlh", "qaa", "und"] do
        assert {:error, message} = cast(%{locale => %{"name" => "x"}}), inspect(locale)
        assert message =~ "not a valid locale"
      end
    end

    test "refuses a locale given twice under different spellings" do
      assert {:error, message} = cast(%{"fr_CA" => %{"name" => "a"}, "fr-CA" => %{"name" => "b"}})
      assert message =~ "more than once"
    end

    test "refuses the literal default locale" do
      assert {:error, message} = cast(%{"en" => %{"name" => "Photo"}}, default_locale: :en)
      assert message =~ "default locale"
    end

    test "does not check a default locale given as a function" do
      assert {:ok, %{"en" => _}} =
               cast(%{"en" => %{"name" => "Photo"}}, default_locale: {Sites, :default_locale, []})
    end

    test "refuses a locale outside the literal locales" do
      assert {:ok, %{"es" => _}} = cast(%{"es" => %{"name" => "Foto"}}, locales: [:es, "fr"])
      assert {:ok, %{"fr" => _}} = cast(%{"fr" => %{"name" => "Photo"}}, locales: [:es, "fr"])
      assert {:error, message} = cast(%{"de" => %{"name" => "Foto"}}, locales: [:es, "fr"])
      assert message =~ "not one of the locales"
    end

    test "does not check locales given as a function" do
      assert {:ok, %{"de" => _}} =
               cast(%{"de" => %{"name" => "Foto"}}, locales: {Sites, :locales, []})
    end
  end

  describe "cast_input/2 fields and values" do
    test "takes field keys as atoms or strings and stores them as strings" do
      assert cast(%{"es" => %{:name => "Foto", "description" => "Una foto"}}) ==
               {:ok, %{"es" => %{"name" => "Foto", "description" => "Una foto"}}}
    end

    test "refuses a field that is not translatable" do
      assert {:error, message} = cast(%{"es" => %{"title" => "x"}})
      assert message =~ "not a translatable field"

      assert {:error, _message} = cast(%{"es" => %{42 => "x"}})
    end

    test "never creates an atom from a field key" do
      field = "definitely_not_an_existing_atom_#{System.unique_integer([:positive])}"

      assert {:error, _message} = cast(%{"es" => %{field => "x"}})

      assert_raise ArgumentError, fn ->
        String.to_existing_atom(field)
      end
    end

    test "applies the base attribute's constraints" do
      assert {:error, message} = cast(%{"es" => %{"name" => "Una fotografía larga"}})
      assert message == "name for es is not valid: length must be less than or equal to 10"
    end

    test "reports a constraint failure or a value that does not cast in plain words" do
      fields = [fields: [count: [type: :integer, constraints: [max: 10]]]]

      assert cast(%{"es" => %{"count" => 50}}, fields) ==
               {:error, "count for es is not valid: must be less than or equal to 10"}

      assert cast(%{"es" => %{"count" => "many"}}, fields) ==
               {:error, "count for es is not valid: is invalid"}
    end

    test "drops nil and empty values, and a locale left with none" do
      assert cast(%{"es" => %{"name" => "", "description" => nil}, "fr" => %{"name" => "Photo"}}) ==
               {:ok, %{"fr" => %{"name" => "Photo"}}}

      assert cast(%{"es" => nil}) == {:ok, %{}}
    end

    test "refuses a locale entry that is not a map" do
      for values <- ["Foto", 42, [name: "Foto"], ~D[2020-01-01], %URI{}] do
        assert {:error, message} = cast(%{"es" => values}), inspect(values)
        assert message =~ "must be a map"
      end
    end
  end

  describe "cast_input/2 with a value that is not a map" do
    test "is nil for nil and an error otherwise" do
      assert cast(nil) == {:ok, nil}

      for value <- ["text", 42, [es: %{}], ~D[2020-01-01], %URI{}] do
        assert {:error, _message} = cast(value), inspect(value)
      end
    end
  end

  describe "stored values" do
    test "cast_stored/2 trusts a stored map and reads anything else as no translations" do
      assert Translations.cast_stored(%{"es" => %{"name" => "Foto"}}, []) ==
               {:ok, %{"es" => %{"name" => "Foto"}}}

      assert Translations.cast_stored(nil, []) == {:ok, nil}
      assert Translations.cast_stored("garbage", []) == {:ok, nil}
    end

    test "dump_to_native/2 writes a map as it is" do
      assert Translations.dump_to_native(%{"es" => %{"name" => "Foto"}}, []) ==
               {:ok, %{"es" => %{"name" => "Foto"}}}

      assert Translations.dump_to_native(nil, []) == {:ok, nil}
      assert Translations.dump_to_native("garbage", []) == :error
    end

    test "cast_stored/2 reads each value with its field's type, keeping one that does not cast" do
      constraints = [fields: [price: [type: :decimal]]]

      assert Translations.cast_stored(%{"es" => %{"price" => "1.5"}}, constraints) ==
               {:ok, %{"es" => %{"price" => Decimal.new("1.5")}}}

      assert Translations.cast_stored(%{"es" => %{"price" => "cheap"}}, constraints) ==
               {:ok, %{"es" => %{"price" => "cheap"}}}
    end

    test "cast_stored/2 keeps a locale entry that is not a map as stored" do
      stored = %{"es" => "Foto", "fr" => %URI{}}
      assert Translations.cast_stored(stored, fields: []) == {:ok, stored}
    end

    test "a struct is not a stored map of translations" do
      assert Translations.cast_stored(%URI{}, []) == {:ok, nil}
      assert Translations.dump_to_native(%URI{}, []) == :error
    end

    test "storage is a map" do
      assert Translations.storage_type([]) == :map
      assert Translations.matches_type?(%{}, [])
      refute Translations.matches_type?("text", [])
    end
  end

  describe "atomic updates" do
    test "cast_atomic/2 passes an expression through and casts a literal" do
      {:ok, constraints} = Ash.Type.init(Translations, fields: @fields)
      expression = Ash.Expr.expr(translations)

      assert Translations.cast_atomic(expression, constraints) == {:atomic, expression}

      assert Translations.cast_atomic(%{"fr_CA" => %{"name" => "Photo"}}, constraints) ==
               {:atomic, %{"fr-CA" => %{"name" => "Photo"}}}

      assert {:error, _message} = Translations.cast_atomic("text", constraints)
    end
  end

  describe "locale lookups in a stored map" do
    test "by_locale_id/1 indexes by CLDR locale id and leaves out keys that are not locales" do
      assert Translations.by_locale_id(@stored) == %{
               "fr-CA": %{"name" => "Photo"},
               es: %{"name" => "Foto"}
             }

      assert Translations.by_locale_id(nil) == %{}
    end

    test "fetch_locale/2 finds a locale however its key is spelled" do
      assert Translations.fetch_locale(@stored, :"fr-CA") == %{"name" => "Photo"}
      assert Translations.fetch_locale(@stored, :fr) == nil
    end

    test "delete_locale/2 removes every entry for the locale" do
      assert Translations.delete_locale(@stored, :"fr-CA") == Map.delete(@stored, "fr_CA")
    end

    test "put_locale_values/3 replaces the locale's entry under its CLDR locale id" do
      assert Translations.put_locale_values(@stored, :"fr-CA", %{"name" => "Image"}) ==
               @stored
               |> Map.delete("fr_CA")
               |> Map.put("fr-CA", %{"name" => "Image"})
    end
  end

  describe "changes to stored translations" do
    test "prepare_change/3 marks the locales left as stored" do
      old = %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo"}}
      new = %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Image"}}

      assert Translations.prepare_change(old, new, []) ==
               {:ok,
                %Changed{
                  translations: %{"fr" => %{"name" => "Image"}},
                  kept: %{es: %{"name" => "Foto"}}
                }}

      assert Translations.prepare_change(nil, new, []) == {:ok, new}
    end

    test "prepare_change/3 matches locales by CLDR locale id, not by spelling" do
      old = %{"fr-CA" => %{"name" => "Photo"}}
      new = %{"fr_CA" => %{"name" => "Photo"}, :es => %{"name" => "Foto"}}

      assert Translations.prepare_change(old, new, []) ==
               {:ok,
                %Changed{
                  translations: %{es: %{"name" => "Foto"}},
                  kept: %{"fr-CA": %{"name" => "Photo"}}
                }}
    end

    test "refuses a changed locale that is also a kept one, however it is spelled" do
      change = %Changed{
        translations: %{"fr_CA" => %{"name" => "Image"}},
        kept: %{"fr-CA": %{"name" => "Photo"}}
      }

      assert {:error, message} = cast(change)
      assert message =~ "the locale fr-CA is given more than once"
    end

    test "writes kept locales under their CLDR locale id" do
      change = %Changed{translations: %{}, kept: %{"fr-CA": %{"name" => "Photo"}}}

      assert cast(change) == {:ok, %{"fr-CA" => %{"name" => "Photo"}}}
    end
  end
end
