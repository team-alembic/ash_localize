defmodule AshLocalize.Translations.ExtensionTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Test.{Category, Media, SiteMedia}
  alias AshLocalize.Translations.Info
  alias AshLocalize.Translations.Verifiers.VerifyTranslations
  alias AshLocalize.Types.Translations

  defp create(resource, attributes) do
    resource
    |> Ash.Changeset.for_create(:create, attributes)
    |> Ash.create()
  end

  describe "the translations attribute" do
    test "is added with the base attributes' types and constraints" do
      attribute = Ash.Resource.Info.attribute(Media, :translations)

      assert attribute.type == Translations
      assert attribute.public?
      refute attribute.allow_nil?
      assert attribute.constraints[:default_locale] == :en
      assert attribute.constraints[:locales] == [:en, :es, :fr]

      assert attribute.constraints[:fields][:name] == [
               type: Ash.Type.String,
               constraints: [max_length: 20, trim?: true, allow_empty?: false]
             ]
    end

    test "takes the container name from the section" do
      assert %{type: Translations} = Ash.Resource.Info.attribute(SiteMedia, :texts)
      assert is_nil(Ash.Resource.Info.attribute(SiteMedia, :translations))
    end

    test "leaves a function default and locale list to be resolved per record" do
      constraints = Ash.Resource.Info.attribute(SiteMedia, :texts).constraints

      assert is_nil(constraints[:default_locale])
      assert is_nil(constraints[:locales])
    end
  end

  describe "the __trans__/1 reflection" do
    test "describes the resource to Localize.Translate" do
      assert Media.__trans__(:fields) == [:name, :description]
      assert Media.__trans__(:container) == :translations
      assert Media.__trans__(:locales) == [:en, :es, :fr]
      assert Media.__trans__(:default_locale) == :en
      assert Media.__trans__(:store) == Localize.Translate.Store.Embedded
      assert Media.__trans__(:store_options) == []
      assert Media.__trans__(:associations) == [:category]
    end

    test "keeps a function default and has no literal locales" do
      assert SiteMedia.__trans__(:default_locale) == {SiteMedia, :site_locale, []}
      assert is_nil(SiteMedia.__trans__(:locales))
      assert SiteMedia.__trans__(:container) == :texts
    end

    test "Info reads the section's options" do
      assert Info.translations_translates!(Media) == [:name, :description]
      assert Info.translations_container!(SiteMedia) == :texts
    end
  end

  describe "writing translations" do
    test "stores them under CLDR locale ids" do
      {:ok, media} = create(Media, %{name: "Photo", translations: %{"fr" => %{name: "Photo FR"}}})

      assert media.translations == %{"fr" => %{"name" => "Photo FR"}}
    end

    test "holds a translation to the base attribute's constraints" do
      assert {:error, %Ash.Error.Invalid{}} =
               create(Media, %{
                 name: "Photo",
                 translations: %{"es" => %{"name" => String.duplicate("x", 21)}}
               })
    end

    test "refuses the default locale and a locale outside the list" do
      assert {:error, %Ash.Error.Invalid{}} =
               create(Media, %{name: "Photo", translations: %{"en" => %{"name" => "Photo"}}})

      assert {:error, %Ash.Error.Invalid{}} =
               create(Media, %{name: "Photo", translations: %{"de" => %{"name" => "Foto"}}})
    end

    test "defaults to no translations" do
      {:ok, media} = create(Media, %{name: "Photo"})

      assert media.translations == %{}
    end
  end

  describe "Localize.Translate on a resource" do
    test "translates a field and the whole record" do
      {:ok, media} =
        create(Media, %{name: "Photo", translations: %{"es" => %{"name" => "Foto"}}})

      assert Localize.Translate.translate(media, :name, :es) == "Foto"
      assert Localize.Translate.translate(media, :name, "es-419") == "Foto"
      assert Localize.Translate.translate(media, :name, :fr) == "Photo"
      assert Localize.Translate.translate(media, :es).name == "Foto"
    end

    test "translates a loaded relationship and leaves an unloaded one" do
      {:ok, category} =
        create(Category, %{name: "Landscape", translations: %{"es" => %{"name" => "Paisaje"}}})

      {:ok, media} =
        create(Media, %{
          name: "Photo",
          category_id: category.id,
          translations: %{"es" => %{"name" => "Foto"}}
        })

      loaded = Ash.load!(media, :category)

      assert Localize.Translate.translate(loaded, :es).category.name == "Paisaje"
      assert %Ash.NotLoaded{} = Localize.Translate.translate(media, :es).category
    end

    test "reads the base attribute for a record's own function default locale" do
      {:ok, media} =
        create(SiteMedia, %{
          name: "Bonjour",
          site_locale: "fr",
          texts: %{"en" => %{"name" => "Hello"}}
        })

      assert Localize.Translate.default_locale(media) == :fr
      assert Localize.Translate.translate(media, :name, :fr) == "Bonjour"
      assert Localize.Translate.translate(media, :name, :en) == "Hello"
    end
  end

  describe "transformer order" do
    # Translating a foreign key is not a real use, but it is the simplest attribute an
    # Ash transformer adds: the extension must run after it to see it.
    test "translates an attribute another Ash transformer adds" do
      name = Module.concat(__MODULE__, "BelongsToProbe")

      quote do
        defmodule unquote(name) do
          use Ash.Resource,
            domain: AshLocalize.Test.Domain,
            data_layer: Ash.DataLayer.Ets,
            extensions: [AshLocalize.Translations]

          translations do
            translates [:name, :category_id]
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, public?: true
          end

          relationships do
            belongs_to :category, AshLocalize.Test.Category, public?: true
          end
        end
      end
      |> Code.compile_quoted()

      assert name.__trans__(:fields) == [:name, :category_id]
      assert Ash.Resource.Info.calculation(name, :translated_category_id)

      assert Keyword.has_key?(
               Ash.Resource.Info.attribute(name, :translations).constraints[:fields],
               :category_id
             )
    end
  end

  describe "the verifier" do
    # Spark reports a verifier's error as a compile-time warning, which fails a build
    # compiled with --warnings-as-errors; the tests call the verifier on the compiled
    # resource's DSL to see the error itself.
    defp verify_resource(section, attributes) do
      name = Module.concat(__MODULE__, "Probe#{System.unique_integer([:positive])}")

      quoted =
        quote do
          defmodule unquote(name) do
            use Ash.Resource,
              domain: AshLocalize.Test.Domain,
              data_layer: Ash.DataLayer.Ets,
              extensions: [AshLocalize.Translations]

            translations do
              unquote(section)
            end

            attributes do
              uuid_primary_key :id
              unquote(attributes)
            end
          end
        end

      ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_quoted(quoted) end)
      VerifyTranslations.verify(name.spark_dsl_config())
    end

    test "accepts a valid section" do
      assert :ok =
               verify_resource(
                 quote(do: translates([:name])),
                 quote(do: attribute(:name, :string))
               )
    end

    test "reports a translated attribute the resource does not define" do
      assert {:error, %Spark.Error.DslError{message: message}} =
               verify_resource(
                 quote(do: translates([:title])),
                 quote(do: attribute(:name, :string))
               )

      assert message =~ "does not define the translated attributes [:title]"
    end

    test "reports a container declared with another type" do
      assert {:error, %Spark.Error.DslError{message: message}} =
               verify_resource(
                 quote(do: translates([:name])),
                 quote do
                   attribute :name, :string
                   attribute :translations, :map
                 end
               )

      assert message =~ "container must be AshLocalize.Types.Translations"
    end

    test "reports a container that is also translated" do
      assert {:error, %Spark.Error.DslError{message: message}} =
               verify_resource(
                 quote do
                   translates([:name])
                   container(:name)
                 end,
                 quote(do: attribute(:name, :string))
               )

      assert message =~ "cannot also be a translated attribute"
    end

    defp verify_policies(field_policies) do
      name = Module.concat(__MODULE__, "PolicyProbe#{System.unique_integer([:positive])}")

      quoted =
        quote do
          defmodule unquote(name) do
            use Ash.Resource,
              domain: AshLocalize.Test.Domain,
              data_layer: Ash.DataLayer.Ets,
              authorizers: [Ash.Policy.Authorizer],
              extensions: [AshLocalize.Translations]

            translations do
              translates [:name]
            end

            attributes do
              uuid_primary_key :id
              attribute :name, :string, public?: true
              attribute :code, :string, public?: true
            end

            policies do
              policy always() do
                authorize_if always()
              end
            end

            # Ash requires every public field in some field policy; a catch-all that
            # allows everything is the common way to satisfy it, and is how a
            # translation would leak past a policy on its base attribute.
            field_policies do
              unquote(field_policies)

              field_policy :* do
                authorize_if always()
              end
            end
          end
        end

      ExUnit.CaptureIO.capture_io(:stderr, fn -> Code.compile_quoted(quoted) end)
      VerifyTranslations.verify(name.spark_dsl_config())
    end

    test "reports a field policy that hides a translated attribute but leaves its translations to the catch-all" do
      assert {:error, %Spark.Error.DslError{message: message}} =
               verify_policies(
                 quote do
                   field_policy :name do
                     authorize_if actor_present()
                   end
                 end
               )

      assert message =~ "[:translations, :translated_name]"
    end

    test "accepts a field policy that also covers the translations and the calculation" do
      assert :ok =
               verify_policies(
                 quote do
                   field_policy [:name, :translations, :translated_name] do
                     authorize_if actor_present()
                   end
                 end
               )
    end

    test "accepts a field policy over untranslated fields only" do
      assert :ok =
               verify_policies(
                 quote do
                   field_policy :code do
                     authorize_if actor_present()
                   end
                 end
               )
    end

    test "reports a literal locale that is not valid" do
      assert {:error, %Spark.Error.DslError{message: message}} =
               verify_resource(
                 quote do
                   translates([:name])
                   default_locale("not a locale")
                 end,
                 quote(do: attribute(:name, :string))
               )

      assert message =~ ~s("not a locale" is not a valid locale)

      assert {:error, %Spark.Error.DslError{}} =
               verify_resource(
                 quote do
                   translates([:name])
                   locales([:en, "not a locale"])
                 end,
                 quote(do: attribute(:name, :string))
               )
    end
  end
end
