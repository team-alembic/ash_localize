defmodule AshLocalize.Translations.TenantTest do
  use AshLocalize.Test.DataCase, async: true

  require Ash.Query

  alias AshLocalize.Test.{Repo, TenantMedia}

  defp create(site, attributes) do
    TenantMedia
    |> Ash.Changeset.for_create(:create, attributes, tenant: site)
    |> Ash.create()
  end

  defp put(record, locale, translation) do
    record
    |> Ash.Changeset.for_update(:put_translation, %{locale: locale, translation: translation})
    |> Ash.update()
  end

  defp translated_name(site, locale) do
    TenantMedia
    |> Ash.Query.load(translated_name: %{locale: locale})
    |> Ash.read_one!(tenant: site)
    |> Map.fetch!(:translated_name)
  end

  describe "writing a whole translations map" do
    test "accepts the site's other locales" do
      assert {:ok, media} =
               create("fr-site", %{name: "Bonjour", translations: %{"en" => %{"name" => "Hello"}}})

      assert media.translations == %{"en" => %{"name" => "Hello"}}
    end

    test "refuses the site's default locale and a locale the site does not hold" do
      assert {:error, error} =
               create("fr-site", %{
                 name: "Bonjour",
                 translations: %{"fr" => %{"name" => "Bonjour"}}
               })

      assert Exception.message(error) =~ "default locale"

      assert {:error, error} =
               create("fr-site", %{name: "Bonjour", translations: %{"es" => %{"name" => "Hola"}}})

      assert Exception.message(error) =~ "not one of the locales"

      assert {:ok, _media} =
               create("en-site", %{name: "Hello", translations: %{"es" => %{"name" => "Hola"}}})

      assert {:error, _error} =
               create("en-site", %{name: "Hello", translations: %{"en" => %{"name" => "Hello"}}})
    end

    test "is checked on update as on create" do
      {:ok, media} = create("fr-site", %{name: "Bonjour"})

      assert {:error, _error} =
               media
               |> Ash.Changeset.for_update(:update, %{
                 translations: %{"fr" => %{"name" => "Bonjour"}}
               })
               |> Ash.update()
    end
  end

  describe "PutTranslation" do
    test "follows each site's locales and default locale" do
      {:ok, french} = create("fr-site", %{name: "Bonjour"})
      {:ok, english} = create("en-site", %{name: "Hello"})

      assert {:ok, _media} = put(french, "en", %{"name" => "Hello"})
      assert {:error, _error} = put(french, "fr", %{"name" => "Bonjour"})
      assert {:error, _error} = put(french, "es", %{"name" => "Hola"})

      assert {:ok, _media} = put(english, "es", %{"name" => "Hola"})
      assert {:error, _error} = put(english, "en", %{"name" => "Hello"})
    end
  end

  describe "the calculation per site" do
    test "reads each site's base attribute for its own default locale" do
      {:ok, _media} =
        create("fr-site", %{name: "Bonjour", translations: %{"en" => %{"name" => "Hello"}}})

      {:ok, _media} =
        create("en-site", %{name: "Hello", translations: %{"es" => %{"name" => "Hola"}}})

      assert translated_name("fr-site", "fr") == "Bonjour"
      assert translated_name("fr-site", "fr-CA") == "Bonjour"
      assert translated_name("fr-site", "en") == "Hello"
      assert translated_name("en-site", "en") == "Hello"
      assert translated_name("en-site", "es-419") == "Hola"
    end

    test "resolves the default from the tenant even for a row that breaks the rule" do
      # Written past the validation, as a row loaded from elsewhere might be: the map
      # holds the site's own default locale.
      Repo.query!(
        "INSERT INTO pg_tenant_media (id, site_id, name, translations) VALUES ($1, $2, $3, $4)",
        [
          Ecto.UUID.dump!(Ecto.UUID.generate()),
          "fr-site",
          "Bonjour",
          %{"fr" => %{"name" => "Salut"}}
        ]
      )

      record = Ash.read_one!(TenantMedia, tenant: "fr-site")

      assert translated_name("fr-site", "fr") == "Bonjour"
      assert Localize.Translate.translate(record, :name, "fr") == "Bonjour"
    end
  end

  describe "a read without a tenant" do
    setup do
      {:ok, _media} =
        create("fr-site", %{name: "Bonjour", translations: %{"en" => %{"name" => "Hello"}}})

      {:ok, _media} =
        create("en-site", %{name: "Hello", translations: %{"es" => %{"name" => "Hola"}}})

      :ok
    end

    defp every_site(locale) do
      TenantMedia
      |> Ash.Query.for_read(:every_site)
      |> Ash.Query.set_context(%{locale: locale})
    end

    defp names_by_site(query) do
      query
      |> Ash.Query.load(:translated_name)
      |> Ash.read!()
      |> Map.new(&{&1.site_id, &1.translated_name})
    end

    test "reads each row in the default locale of its own tenant" do
      # French first: the French site's base text is French, so it is read before
      # its English translation; the English site has no French and reads its base.
      assert names_by_site(every_site([:fr, :en])) == %{
               "fr-site" => "Bonjour",
               "en-site" => "Hello"
             }

      assert names_by_site(every_site("es")) == %{"fr-site" => "Bonjour", "en-site" => "Hola"}
      assert names_by_site(every_site("en")) == %{"fr-site" => "Hello", "en-site" => "Hello"}
    end

    test "filters and sorts by the value read in each row's default" do
      sites =
        [:fr, :en]
        |> every_site()
        |> Ash.Query.filter(translated_name == "Bonjour")
        |> Ash.read!()
        |> Enum.map(& &1.site_id)

      assert sites == ["fr-site"]

      sorted =
        [:fr, :en]
        |> every_site()
        |> Ash.Query.sort(:translated_name)
        |> Ash.read!()
        |> Enum.map(& &1.name)

      assert sorted == ["Bonjour", "Hello"]
    end
  end
end
