defmodule AshLocalize.Translations.CalculationsTest do
  # The test resources keep a private ETS table per process, and the locale is per
  # process, so these tests run at once safely.
  use ExUnit.Case, async: true

  require Ash.Query

  alias Ash.Resource.Info
  alias AshLocalize.Test.{ActorLocaleMedia, Media, SiteMedia}

  setup do
    media =
      for {name, translations} <- [
            {"Photo", %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}}},
            {"Video", %{"es" => %{"name" => "Vídeo"}}},
            {"Audio", %{}}
          ] do
        Media
        |> Ash.Changeset.for_create(:create, %{name: name, translations: translations})
        |> Ash.create!()
      end

    [media: media]
  end

  defp translated_names(query \\ Media, locale) do
    query
    |> Ash.Query.load(translated_name: %{locale: locale})
    |> Ash.read!()
    |> Map.new(&{&1.name, &1.translated_name})
  end

  describe "loading translated_<field>" do
    test "reads the requested locale and falls back to the base attribute" do
      assert translated_names("es") == %{
               "Photo" => "Foto",
               "Video" => "Vídeo",
               "Audio" => "Audio"
             }

      assert translated_names("fr") == %{
               "Photo" => "Photo FR",
               "Video" => "Video",
               "Audio" => "Audio"
             }
    end

    test "walks the CLDR parent chain" do
      assert translated_names("es-419")["Photo"] == "Foto"
      assert translated_names("fr-CA")["Photo"] == "Photo FR"
    end

    test "reads the base attribute for the default locale" do
      assert translated_names("en") == %{
               "Photo" => "Photo",
               "Video" => "Video",
               "Audio" => "Audio"
             }
    end

    test "reads the base attribute for a locale the resource does not hold, or one that is not valid" do
      for locale <- ["de", "not a locale", ""] do
        assert translated_names(locale) == %{
                 "Photo" => "Photo",
                 "Video" => "Video",
                 "Audio" => "Audio"
               },
               inspect(locale)
      end
    end

    test "takes the locale from the query context when no argument is given" do
      names =
        Media
        |> Ash.Query.set_context(%{locale: "es"})
        |> Ash.Query.load(:translated_name)
        |> Ash.read!()
        |> Map.new(&{&1.name, &1.translated_name})

      assert names["Photo"] == "Foto"
    end

    test "takes the application default, not the process locale, when there is neither" do
      Localize.put_locale(:fr)

      names =
        Media
        |> Ash.Query.load(:translated_name)
        |> Ash.read!()
        |> Map.new(&{&1.name, &1.translated_name})

      assert names["Photo"] == "Photo"
    end

    test "is added for each translated attribute with the base attribute's type" do
      calculation = Info.calculation(Media, :translated_description)

      assert calculation.type == Ash.Type.String
      assert [%{name: :locale}] = calculation.arguments
    end
  end

  describe "one locale rule with the Format* calculations" do
    setup do
      record =
        ActorLocaleMedia
        |> Ash.Changeset.for_create(:create, %{
          name: "Photo",
          views: 1234.5,
          translations: %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo FR"}}
        })
        |> Ash.create!()

      [record: record]
    end

    defp read_and_format(query) do
      query
      |> Ash.Query.load([:translated_name, :formatted_views])
      |> Ash.read_one!()
      |> Map.take([:translated_name, :formatted_views])
    end

    defp formatted(number, locale) do
      {:ok, string} = Localize.Number.to_string(number, locale: locale)
      string
    end

    test "both take the query's :locale context" do
      result =
        ActorLocaleMedia
        |> Ash.Query.set_context(%{locale: "fr"})
        |> read_and_format()

      assert result == %{translated_name: "Photo FR", formatted_views: formatted(1234.5, :fr)}
    end

    test "both take the actor's locale when actor_locale is set" do
      result =
        ActorLocaleMedia
        |> Ash.Query.for_read(:read, %{}, actor: %{lang: "es"})
        |> read_and_format()

      assert result == %{translated_name: "Foto", formatted_views: formatted(1234.5, :es)}
    end

    test "the query's context wins over the actor" do
      result =
        ActorLocaleMedia
        |> Ash.Query.for_read(:read, %{}, actor: %{lang: "es"})
        |> Ash.Query.set_context(%{locale: "fr"})
        |> read_and_format()

      assert result == %{translated_name: "Photo FR", formatted_views: formatted(1234.5, :fr)}
    end

    test "both ignore the process locale and take the application default" do
      Localize.put_locale(:fr)

      assert read_and_format(ActorLocaleMedia) == %{
               translated_name: "Photo",
               formatted_views: formatted(1234.5, :en)
             }
    end
  end

  describe "filtering and sorting" do
    test "filters on the translated value" do
      names =
        Media
        |> Ash.Query.filter(translated_name(locale: "es") == "Foto")
        |> Ash.read!()
        |> Enum.map(& &1.name)

      assert names == ["Photo"]
    end

    test "sorts on the translated value" do
      names =
        Media
        |> Ash.Query.sort(translated_name: {%{locale: "es"}, :asc})
        |> Ash.read!()
        |> Enum.map(& &1.name)

      assert names == ["Audio", "Photo", "Video"]
    end
  end

  describe "agreement with Localize.Translate.translate/3" do
    test "for every record and locale", %{media: media} do
      for locale <- ["es", "es-419", "fr", "fr-CA", "en", "en-AU", "de", "not a locale"] do
        loaded = translated_names(locale)

        for record <- media do
          assert loaded[record.name] == Localize.Translate.translate(record, :name, locale),
                 "#{record.name} in #{inspect(locale)}"
        end
      end
    end
  end

  describe "a default locale not among the locales" do
    alias AshLocalize.Test.UnlistedDefaultMedia

    test "is kept in the chain, so its base attribute is read, as translate/3 does" do
      record =
        UnlistedDefaultMedia
        |> Ash.Changeset.for_create(:create, %{
          name: "Photo",
          translations: %{"es" => %{"name" => "Foto"}}
        })
        |> Ash.create!()

      for locale <- [[:en, :es], "en", "en-AU", [:es, :en], "es"] do
        loaded =
          UnlistedDefaultMedia
          |> Ash.Query.set_context(%{locale: locale})
          |> Ash.Query.load(:translated_name)
          |> Ash.read_one!()
          |> Map.fetch!(:translated_name)

        assert loaded == Localize.Translate.translate(record, :name, locale), inspect(locale)
      end
    end
  end

  describe "a function default locale" do
    test "is resolved with nil for a query, and the query's context can give it" do
      media =
        SiteMedia
        |> Ash.Changeset.for_create(:create, %{
          name: "Bonjour",
          site_locale: "fr",
          texts: %{"en" => %{"name" => "Hello"}}
        })
        |> Ash.create!()

      load = fn query, locale ->
        query
        |> Ash.Query.load(translated_name: %{locale: locale})
        |> Ash.read_one!()
        |> Map.fetch!(:translated_name)
      end

      assert load.(SiteMedia, "en") == "Hello"
      assert load.(SiteMedia, "fr") == "Bonjour"
      assert load.(Ash.Query.set_context(SiteMedia, %{default_locale: "fr"}), "fr") == "Bonjour"
      assert load.(Ash.Query.set_context(SiteMedia, %{default_locale: "en"}), "en") == "Bonjour"

      # A context default that is not a valid locale is no default.
      assert load.(Ash.Query.set_context(SiteMedia, %{default_locale: "not a locale"}), "en") ==
               "Hello"

      assert Localize.Translate.translate(media, :name, :en) == "Hello"
    end
  end
end
