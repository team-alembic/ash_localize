defmodule AshLocalize.Translations.PostgresTest do
  use AshLocalize.Test.DataCase, async: true

  require Ash.Query

  alias AshLocalize.Test.PgMedia

  setup do
    media =
      for {name, translations} <- [
            {"Photo", %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}}},
            {"Video", %{"es" => %{"name" => "Vídeo"}}},
            {"Audio", %{}}
          ] do
        PgMedia
        |> Ash.Changeset.for_create(:create, %{name: name, translations: translations})
        |> Ash.create!()
      end

    [media: media]
  end

  defp translated_names(query \\ PgMedia, locale) do
    query
    |> Ash.Query.load(translated_name: %{locale: locale})
    |> Ash.read!()
    |> Map.new(&{&1.name, &1.translated_name})
  end

  defp capture_sql(fun) do
    test = self()
    handler = "capture-sql-#{System.unique_integer([:positive])}"

    :telemetry.attach(
      handler,
      [:ash_localize, :test, :repo, :query],
      fn _event, _measurements, metadata, _config -> send(test, {:sql, metadata.query}) end,
      nil
    )

    try do
      fun.()
    after
      :telemetry.detach(handler)
    end

    collect_sql([])
  end

  defp collect_sql(queries) do
    receive do
      {:sql, query} -> collect_sql([query | queries])
    after
      0 -> queries
    end
  end

  describe "the calculation in SQL" do
    test "runs in the database as a chain of jsonb lookups with null tests" do
      queries = capture_sql(fn -> translated_names("fr-CA") end)

      assert Enum.any?(queries, &(&1 =~ "jsonb_extract_path_text" and &1 =~ "IS NULL"))
    end

    test "reads the locale, its CLDR parents and the base attribute" do
      assert translated_names("es") == %{
               "Photo" => "Foto",
               "Video" => "Vídeo",
               "Audio" => "Audio"
             }

      assert translated_names("fr-CA")["Photo"] == "Photo FR"
      assert translated_names("en")["Photo"] == "Photo"
      assert translated_names("de")["Photo"] == "Photo"
    end

    test "agrees with Localize.Translate.translate/3 for every record and locale", %{media: media} do
      for locale <- ["es", "es-419", "fr", "fr-CA", "en", "en-AU", "de", "not a locale"] do
        loaded = translated_names(locale)

        for record <- media do
          assert loaded[record.name] == Localize.Translate.translate(record, :name, locale),
                 "#{record.name} in #{inspect(locale)}"
        end
      end
    end

    test "filters and sorts in SQL" do
      filtered =
        PgMedia
        |> Ash.Query.filter(translated_name(locale: "es") == "Foto")
        |> Ash.read!()
        |> Enum.map(& &1.name)

      sorted =
        PgMedia
        |> Ash.Query.sort(translated_name: {%{locale: "es"}, :asc})
        |> Ash.read!()
        |> Enum.map(& &1.name)

      assert filtered == ["Photo"]
      assert sorted == ["Audio", "Photo", "Video"]
    end

    test "takes the locale from the query context" do
      names =
        PgMedia
        |> Ash.Query.set_context(%{locale: "es"})
        |> Ash.Query.load(:translated_name)
        |> Ash.read!()
        |> Map.new(&{&1.name, &1.translated_name})

      assert names["Video"] == "Vídeo"
    end
  end

  describe "collation of the calculation in SQL" do
    setup do
      words =
        for {name, translations} <- [
              {"Zebra", %{}},
              {"Öl", %{}},
              {"Ofen", %{"es" => %{"name" => "Horno"}}},
              {"Äpfel", %{}},
              {"Apfel", %{}}
            ] do
          PgMedia
          |> Ash.Changeset.for_create(:create, %{name: name, translations: translations})
          |> Ash.create!()
        end

      [words: Enum.map(words, & &1.id)]
    end

    defp sorted_words(ids, locale) do
      PgMedia
      |> Ash.Query.filter(id in ^ids)
      |> Ash.Query.sort(translated_name: {%{locale: locale}, :asc})
      |> Ash.read!()
      |> Enum.map(& &1.name)
    end

    test "sorts by the requested locale, also one the resource does not translate into", %{
      words: ids
    } do
      assert sorted_words(ids, "de") == ["Apfel", "Äpfel", "Ofen", "Öl", "Zebra"]
      assert sorted_words(ids, "sv") == ["Apfel", "Ofen", "Zebra", "Äpfel", "Öl"]
    end

    test "sorts the value read in the chain, a translation where there is one", %{words: ids} do
      assert sorted_words(ids, "es") == ["Apfel", "Äpfel", "Ofen", "Öl", "Zebra"]
    end

    test "compares by the requested locale in a filter", %{words: ids} do
      after_z = fn locale ->
        PgMedia
        |> Ash.Query.filter(id in ^ids and translated_name(locale: ^locale) > "Z")
        |> Ash.read!()
        |> Enum.map(& &1.name)
        |> Enum.sort()
      end

      assert after_z.("sv") == ["Zebra", "Äpfel", "Öl"]
      assert after_z.("de") == ["Zebra"]
    end

    test "writes the ICU collation of the locale in the SQL" do
      queries = capture_sql(fn -> translated_names("sv-FI") end)

      assert Enum.any?(queries, &(&1 =~ ~s|COLLATE "sv-FI-x-icu"|))
    end

    test "collates by the default locale for a locale that is not valid", %{words: ids} do
      queries = capture_sql(fn -> sorted_words(ids, "not a locale") end)

      assert Enum.any?(queries, &(&1 =~ ~s|COLLATE "en-x-icu"|))
    end
  end

  describe "atomic writes on AshPostgres" do
    defp put(record, locale, translation) do
      record
      |> Ash.Changeset.for_update(:put_translation, %{locale: locale, translation: translation})
      |> Ash.update()
    end

    defp stored(record) do
      Ash.get!(PgMedia, record.id).translations
    end

    test "merge in the database with jsonb_set", %{media: [photo | _rest]} do
      queries = capture_sql(fn -> put(photo, "es", %{"description" => "Una foto"}) end)

      assert Enum.any?(queries, &(&1 =~ "UPDATE" and &1 =~ "jsonb_set"))
    end

    test "keep other locales and fields, remove a nil field, and drop an emptied locale",
         %{media: [photo | _rest]} do
      {:ok, _updated} = put(photo, "es", %{"description" => "Una foto"})
      assert stored(photo)["es"] == %{"name" => "Foto", "description" => "Una foto"}
      assert stored(photo)["fr"] == %{"name" => "Photo FR"}

      {:ok, _updated} = put(photo, "es", %{"name" => nil})
      assert stored(photo)["es"] == %{"description" => "Una foto"}

      {:ok, _updated} = put(photo, "es", %{"description" => ""})
      assert stored(photo) == %{"fr" => %{"name" => "Photo FR"}}
    end

    test "remove a field given a whitespace-only value, as the Elixir path does",
         %{media: [photo | _rest]} do
      {:ok, _updated} = put(photo, "es", %{"description" => "Una foto"})
      {:ok, _updated} = put(photo, "es", %{"name" => "   "})
      assert stored(photo)["es"] == %{"description" => "Una foto"}

      {:ok, _updated} = put(photo, "es", %{"description" => " \t "})
      refute Map.has_key?(stored(photo), "es")
    end

    test "keep both of two writes made from stale copies of one record", %{
      media: [_photo, video, _audio]
    } do
      stale = Ash.get!(PgMedia, video.id)
      also_stale = Ash.get!(PgMedia, video.id)

      {:ok, _updated} = put(stale, "fr", %{"name" => "Vidéo FR"})
      {:ok, _updated} = put(also_stale, "es", %{"description" => "Un vídeo"})

      assert stored(video) == %{
               "es" => %{"name" => "Vídeo", "description" => "Un vídeo"},
               "fr" => %{"name" => "Vidéo FR"}
             }
    end

    test "update many records in one atomic bulk update" do
      result =
        Ash.bulk_update!(
          PgMedia,
          :put_translation,
          %{locale: "fr", translation: %{"description" => "Média"}},
          strategy: :atomic,
          return_records?: true
        )

      assert result.status == :success
      assert length(result.records) == 3
      assert Enum.all?(result.records, &(&1.translations["fr"]["description"] == "Média"))
    end

    test "return an error, never raise, for a translation that is not a map of names",
         %{media: [photo | _rest]} do
      for translation <- [~D[2020-01-01], %{{1, 2} => "x"}, %{nil => "x"}] do
        assert {:error, _error} = put(photo, "es", translation), inspect(translation)
      end
    end

    test "still validate the locale, the fields and the constraints", %{media: [photo | _rest]} do
      assert {:error, _error} = put(photo, "not a locale", %{"name" => "x"})
      assert {:error, _error} = put(photo, "en", %{"name" => "Photo"})
      assert {:error, _error} = put(photo, "de", %{"name" => "Foto"})
      assert {:error, _error} = put(photo, "es", %{"title" => "x"})
      assert {:error, _error} = put(photo, "es", %{"title" => nil})
      assert {:error, _error} = put(photo, "es", %{"name" => String.duplicate("x", 21)})

      assert stored(photo) == %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}}
    end

    test "return an error from an atomic bulk update, never raise" do
      for {action, input} <- [
            {:put_translation, %{locale: "not a locale", translation: %{"name" => "x"}}},
            {:put_translation, %{locale: "es", translation: %{"title" => nil}}},
            {:remove_translation, %{locale: "not a locale"}}
          ] do
        result = Ash.bulk_update(PgMedia, action, input, strategy: :atomic, return_errors?: true)
        assert result.status == :error, inspect(input)
      end
    end

    test "remove a locale in the database", %{media: [photo | _rest]} do
      queries =
        capture_sql(fn ->
          photo
          |> Ash.Changeset.for_update(:remove_translation, %{locale: "es"})
          |> Ash.update!()
        end)

      assert Enum.any?(queries, &(&1 =~ "UPDATE"))
      assert stored(photo) == %{"fr" => %{"name" => "Photo FR"}}
    end
  end

  describe "the write changes on AshPostgres" do
    test "PutTranslation and RemoveTranslation round-trip through jsonb", %{
      media: [photo | _rest]
    } do
      {:ok, updated} =
        photo
        |> Ash.Changeset.for_update(:put_translation, %{
          locale: "es",
          translation: %{"description" => "Una foto"}
        })
        |> Ash.update()

      reloaded = Ash.get!(PgMedia, updated.id)

      assert reloaded.translations == %{
               "es" => %{"name" => "Foto", "description" => "Una foto"},
               "fr" => %{"name" => "Photo FR"}
             }

      {:ok, removed} =
        reloaded
        |> Ash.Changeset.for_update(:remove_translation, %{locale: "fr"})
        |> Ash.update()

      assert Ash.get!(PgMedia, removed.id).translations == %{
               "es" => %{"name" => "Foto", "description" => "Una foto"}
             }
    end

    test "a value written is read back by the calculation in SQL", %{
      media: [_photo, _video, audio]
    } do
      audio
      |> Ash.Changeset.for_update(:put_translation, %{
        locale: "fr",
        translation: %{"name" => "Audio FR"}
      })
      |> Ash.update!()

      assert translated_names("fr-CA")["Audio"] == "Audio FR"
    end

    test "RebaseTranslations writes the old default's text through jsonb", %{
      media: [photo | _rest]
    } do
      # Written when the default was French, so the base text replaces the stale "fr"
      # translation; there is no English translation to move into the base.
      {:ok, rebased} =
        photo
        |> Ash.Changeset.for_update(:rebase_translations, %{from: "fr"})
        |> Ash.update()

      assert Ash.get!(PgMedia, rebased.id).translations == %{
               "es" => %{"name" => "Foto"},
               "fr" => %{"name" => "Photo"}
             }

      assert translated_names("fr")["Photo"] == "Photo"
    end
  end
end
