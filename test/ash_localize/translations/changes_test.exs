defmodule AshLocalize.Translations.ChangesTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Test.{Media, SiteMedia}

  defp media(translations \\ %{}) do
    Media
    |> Ash.Changeset.for_create(:create, %{
      name: "Photo",
      description: "A photo",
      translations: translations
    })
    |> Ash.create!()
  end

  defp put(record, locale, translation) do
    record
    |> Ash.Changeset.for_update(:put_translation, %{locale: locale, translation: translation})
    |> Ash.update()
  end

  defp remove(record, locale) do
    record
    |> Ash.Changeset.for_update(:remove_translation, %{locale: locale})
    |> Ash.update()
  end

  defp error_messages({:error, %{errors: errors}}) do
    Enum.map_join(errors, "; ", &Exception.message/1)
  end

  describe "PutTranslation" do
    test "adds a locale under its CLDR locale id" do
      # CLDR has no data of its own for a language's default region, so es-ES is es.
      assert {:ok, updated} = put(media(), "es_ES", %{"name" => "Foto"})
      assert updated.translations == %{"es" => %{"name" => "Foto"}}

      # fr-CA is its own CLDR locale, and not one Media lists, so the calculation
      # would never read it.
      assert error_messages(put(media(), "fr_CA", %{"name" => "Photo CA"})) =~
               "fr-CA is not one of the locales"
    end

    test "merges into a locale and keeps the other locales and fields" do
      record = media(%{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}})

      assert {:ok, updated} = put(record, :es, %{description: "Una foto"})

      assert updated.translations == %{
               "es" => %{"name" => "Foto", "description" => "Una foto"},
               "fr" => %{"name" => "Photo FR"}
             }
    end

    test "removes a field given as nil or empty, and a locale left with none" do
      record = media(%{"es" => %{"name" => "Foto", "description" => "Una foto"}})

      assert {:ok, updated} = put(record, "es", %{"name" => nil})
      assert updated.translations == %{"es" => %{"description" => "Una foto"}}

      assert {:ok, updated} = put(updated, "es", %{"description" => ""})
      assert updated.translations == %{}
    end

    test "removes a field given a whitespace-only value, as nil or empty would" do
      record = media(%{"es" => %{"name" => "Foto", "description" => "Una foto"}})

      assert {:ok, updated} = put(record, "es", %{"name" => "   "})
      assert updated.translations == %{"es" => %{"description" => "Una foto"}}

      assert {:ok, updated} = put(updated, "es", %{"description" => " \t "})
      assert updated.translations == %{}
    end

    test "holds values to the base attribute's constraints" do
      assert {:error, _error} = put(media(), "es", %{"name" => String.duplicate("x", 21)})
    end

    test "refuses an unknown field, a value that is not a map and a locale that is not valid" do
      assert {:error, _error} = put(media(), "es", %{"title" => "x"})
      assert error_messages(put(media(), "es", "Foto")) =~ "must be a map"

      assert error_messages(put(media(), "not a locale", %{"name" => "x"})) =~
               "not a valid locale"
    end

    test "returns an error, never raises, for a translation that is not a map of names" do
      for translation <- [~D[2020-01-01], %URI{}, %{{1, 2} => "x"}, %{nil => "x"}, %{42 => "x"}] do
        assert {:error, _error} = put(media(), "es", translation), inspect(translation)
      end
    end

    test "refuses the literal default locale and a locale outside the literal list" do
      assert {:error, _error} = put(media(), "en", %{"name" => "Photo"})
      assert {:error, _error} = put(media(), "de", %{"name" => "Foto"})
    end

    test "the translation is read back by the calculation" do
      {:ok, updated} = put(media(), "es", %{"name" => "Foto"})

      assert Ash.load!(updated, translated_name: %{locale: "es-419"}).translated_name == "Foto"
    end
  end

  describe "PutTranslation with function locales and default" do
    defp site_media(site_locale) do
      SiteMedia
      |> Ash.Changeset.for_create(:create, %{name: "Base", site_locale: site_locale})
      |> Ash.create!()
    end

    test "allows only the locales the function returns" do
      assert {:ok, _updated} = put(site_media("en"), "fr", %{"name" => "Bonjour"})

      assert error_messages(put(site_media("en"), "de", %{"name" => "Hallo"})) =~
               "not one of the locales"
    end

    test "refuses the record's own default locale" do
      assert error_messages(put(site_media("fr"), "fr", %{"name" => "Bonjour"})) =~
               "default locale"

      assert {:ok, _updated} = put(site_media("fr"), "en", %{"name" => "Hello"})
    end

    test "skips a locale the function returns that is not valid" do
      assert {:ok, _updated} = put(site_media("de"), "en", %{"name" => "Hello"})

      assert error_messages(put(site_media("de"), "fr", %{"name" => "Bonjour"})) =~
               "not one of the locales"
    end

    test "allows no locale when the function returns no list" do
      assert error_messages(put(site_media(nil), "fr", %{"name" => "Bonjour"})) =~
               "not one of the locales"
    end
  end

  describe "RemoveTranslation" do
    test "removes one locale and keeps the others" do
      record = media(%{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}})

      assert {:ok, updated} = remove(record, "es")
      assert updated.translations == %{"fr" => %{"name" => "Photo FR"}}
    end

    test "matches the locale by its CLDR locale id" do
      record = media(%{"es-ES" => %{"name" => "Foto"}})

      assert {:ok, updated} = remove(record, :es_ES)
      assert updated.translations == %{}
    end

    test "leaves the record as it is for a locale with no translations" do
      record = media(%{"fr" => %{"name" => "Photo FR"}})

      assert {:ok, updated} = remove(record, "es")
      assert updated.translations == %{"fr" => %{"name" => "Photo FR"}}
    end

    test "refuses a locale that is not valid" do
      assert error_messages(remove(media(), "not a locale")) =~ "not a valid locale"
    end
  end
end
