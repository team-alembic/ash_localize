if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations do
    @translations %Spark.Dsl.Section{
      name: :translations,
      describe: """
      Declares the attributes a resource translates and where their translations live.
      """,
      examples: [
        """
        translations do
          translates [:name, :description]
          default_locale :en
          locales [:en, :es, :fr]
        end
        """,
        """
        translations do
          translates [:name]
          default_locale {MyApp.Sites, :default_locale, []}
          locales {MyApp.Sites, :locales, []}
        end
        """
      ],
      schema: [
        translates: [
          type: {:list, :atom},
          required: true,
          doc:
            "The attributes whose values are translated. Each must be an attribute of the resource."
        ],
        container: [
          type: :atom,
          default: :translations,
          doc: "The name of the attribute that holds the translations."
        ],
        default_locale: [
          type: {:or, [:atom, :string, :mfa]},
          doc:
            "The locale the base attributes are written in: a locale, or a `{module, function, args}` " <>
              "called with the record, or `nil` for a query, as `Localize.Translate.default_locale/1` " <>
              "describes."
        ],
        locales: [
          type: {:or, [{:list, {:or, [:atom, :string]}}, :mfa]},
          doc:
            "The locales a record may hold translations for: a list, or a `{module, function, args}` " <>
              "called with the changeset. Leaving it out allows any valid locale."
        ],
        tenants: [
          type: :mfa,
          doc:
            "For a resource with attribute multitenancy and a `default_locale` function: a " <>
              "`{module, function, args}` returning the values its tenant attribute takes. A " <>
              "read without a tenant, such as one that bypasses multitenancy, resolves each " <>
              "tenant's default locale from it, so each row is read in its own tenant's default."
        ],
        actor_locale: [
          type: {:or, [{:fun, 1}, {:tuple, [:atom, :atom]}]},
          doc:
            "An actor-locale extractor for the `translated_<field>` calculations, a one-arity " <>
              "function or a `{module, function}` pair, as for `AshLocalize.Context.locale/2`. " <>
              "Give the `Format*` calculations of the resource the same one, so they read and " <>
              "format in the same locale."
        ]
      ]
    }

    @moduledoc """
    An Ash extension for embedded, CLDR-aware translations, built on
    `Localize.Translate`.

    A resource that uses the extension keeps the translations of its attributes in one
    map attribute, of type `AshLocalize.Types.Translations`, stored as `jsonb`
    by AshPostgres in the shape `Localize.Translate.Store.Embedded` reads:

        %{"es" => %{"name" => "Foto"}, "fr" => %{"name" => "Photo"}}

    The extension adds that attribute, holding each translated value to its base
    attribute's type and constraints, and defines `__trans__/1`, so the resource is
    translatable by `Localize.Translate.translate/2,3` and its related records are
    translated with it.

        defmodule MyApp.Media do
          use Ash.Resource,
            domain: MyApp.Runtime,
            data_layer: AshPostgres.DataLayer,
            extensions: [AshLocalize.Translations]

          translations do
            translates [:name, :description]
            default_locale :en
          end

          attributes do
            uuid_primary_key :id
            attribute :name, :string, constraints: [max_length: 255]
            attribute :description, :string
          end
        end

    For each translated attribute it adds a `translated_<field>` calculation,
    `AshLocalize.Calculations.Translated`, which walks the requested locale's
    CLDR fallback chain and falls back to the base attribute. It is an expression, so it
    can be loaded, filtered and sorted, and AshPostgres runs it in SQL:

        MyApp.Media
        |> Ash.Query.filter(translated_name(locale: "fr") == "Photo")
        |> Ash.Query.sort(translated_name: {%{locale: "fr"}, :asc})
        |> Ash.Query.load(translated_name: %{locale: "fr"})
        |> Ash.read!()

    The calculation resolves its locale by the rule every AshLocalize calculation
    follows, `AshLocalize.Context`: the `:locale` argument, the query's `:locale`
    context, the actor's locale when `actor_locale` is set, then
    `AshLocalize.default_locale/0`. The process locale is not read, so a translated
    value and a formatted one in the same query are always in the same locale. On
    AshPostgres a string value takes the ICU collation of that locale, so it sorts and
    compares in the reader's order.

    `locales` and `default_locale` can be functions, for a resource whose languages are
    chosen per tenant. `locales` is called with the changeset and `default_locale` with
    the record; with attribute multitenancy a query calls `default_locale` with a record
    holding just the tenant, so the function should read nothing but the tenant
    attribute. Without attribute multitenancy a query calls it with `nil`, and takes the
    default from its `:default_locale` context instead. A read with no tenant, such as one
    that bypasses multitenancy, reads each row in its own tenant's default when the
    section has a `tenants` function. Every write is held to them, whether it sets the whole
    attribute or one locale, through `AshLocalize.Validations.RuntimeLocales`
    and the write changes.

    A field policy that hides a translated attribute must also cover the translations
    attribute and the `translated_<field>` calculation, which hold and read the same
    text; the verifier reports one that does not. A query that selects attributes
    explicitly must select the translations attribute for `Localize.Translate.translate/2,3`
    to read it; the calculation reads the column itself.

    `AshLocalize.Changes.PutTranslation` and
    `AshLocalize.Changes.RemoveTranslation` write one locale and keep the
    others. On AshPostgres they run atomically, merging into the `jsonb` column in the
    database, which needs the `"ash-functions"` extension in the repo's
    `installed_extensions`, as AshPostgres sets up by default. On other data layers,
    and for a resource whose `default_locale` is a function, they run in Elixir and the
    action needs `require_atomic? false`. `AshLocalize.Changes.RebaseTranslations`
    moves a record's text onto a new default locale, when the default changes.

    ## DSL

    #{Spark.Dsl.Extension.doc_index([@translations])}

    #{Spark.Dsl.Extension.doc([@translations])}

    """

    use Spark.Dsl.Extension,
      sections: [@translations],
      transformers: [AshLocalize.Translations.Transformers.AddTranslations],
      verifiers: [AshLocalize.Translations.Verifiers.VerifyTranslations]
  end
end
