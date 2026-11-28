defmodule AshLocalize.Translations.RebaseTest do
  # The test resources keep a private ETS table per process, so these tests run at once
  # safely.
  use ExUnit.Case, async: true

  alias AshLocalize.Test.{Media, SiteMedia}

  defp create_media(attributes) do
    Media
    |> Ash.Changeset.for_create(:create, attributes)
    |> Ash.create!()
  end

  defp create_site_media(attributes) do
    SiteMedia
    |> Ash.Changeset.for_create(:create, attributes)
    |> Ash.create!()
  end

  defp rebase(record, arguments) do
    record
    |> Ash.Changeset.for_update(:rebase_translations, arguments)
    |> Ash.update()
  end

  describe "a literal default locale" do
    test "keeps the base value of a field with no translation in the new default" do
      # Written when the default was Spanish; the resource's default is now English.
      media = create_media(%{name: "Foto", translations: %{"fr" => %{"name" => "Image"}}})

      assert {:ok, rebased} = rebase(media, %{from: "es"})

      assert rebased.name == "Foto"
      assert rebased.translations["es"] == %{"name" => "Foto"}
    end

    test "changes nothing when the old default is the record's default" do
      media = create_media(%{name: "Photo", translations: %{"fr" => %{"name" => "Image"}}})

      for from <- ["en", "en-US", "en_US"] do
        assert {:ok, rebased} = rebase(media, %{from: from}), from
        assert rebased.name == "Photo"
        assert rebased.translations == %{"fr" => %{"name" => "Image"}}
      end
    end

    test "refuses an old default that is not a valid locale or not one the resource holds" do
      media = create_media(%{name: "Foto"})

      assert {:error, error} = rebase(media, %{from: "not a locale"})
      assert Exception.message(error) =~ "is not a valid locale"

      assert {:error, error} = rebase(media, %{from: "de"})
      assert Exception.message(error) =~ "not one of the locales"
    end
  end

  describe "a function default locale" do
    test "moves the base text to the old default and the new default's text to the base" do
      media =
        create_site_media(%{
          name: "Photo",
          site_locale: "en",
          texts: %{"fr" => %{"name" => "Image"}}
        })

      assert {:ok, rebased} = rebase(media, %{site_locale: "fr", from: "en"})

      assert rebased.name == "Image"
      assert rebased.texts == %{"en" => %{"name" => "Photo"}}
    end

    test "matches locales by CLDR locale id" do
      media =
        create_site_media(%{
          name: "Photo",
          site_locale: "en_US",
          texts: %{"fr" => %{"name" => "Image"}}
        })

      assert {:ok, rebased} = rebase(media, %{site_locale: "fr-FR", from: "en-US"})

      assert rebased.name == "Image"
      assert rebased.texts == %{"en" => %{"name" => "Photo"}}
    end

    test "rebases a site's records as a bulk update with the stream strategy" do
      create_site_media(%{
        name: "Photo",
        site_locale: "en",
        texts: %{"fr" => %{"name" => "Image"}}
      })

      create_site_media(%{name: "Video", site_locale: "en"})

      assert %Ash.BulkResult{status: :success} =
               Ash.bulk_update(SiteMedia, :rebase_translations, %{site_locale: "fr", from: "en"},
                 strategy: [:stream]
               )

      rebased =
        SiteMedia
        |> Ash.read!()
        |> Map.new(&{&1.name, &1.texts})

      assert rebased == %{
               "Image" => %{"en" => %{"name" => "Photo"}},
               "Video" => %{"en" => %{"name" => "Video"}}
             }
    end

    test "refuses a record with no default locale" do
      media = create_site_media(%{name: "Photo"})

      assert {:error, error} = rebase(media, %{from: "en"})
      assert Exception.message(error) =~ "no default locale"
    end
  end
end
