if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Translations.Transformers.AddTranslations do
    @moduledoc """
    Adds the translations attribute and a `translated_<field>` calculation per
    translated attribute to a resource, and defines its `__trans__/1` reflection, so
    `Localize.Translate` can translate it. When `locales` or `default_locale` is a
    function it also adds `AshLocalize.Validations.RuntimeLocales`, so a write
    of the whole attribute is held to those functions.

    The attribute is of type `AshLocalize.Types.Translations`, with each
    translated attribute's type and constraints as the type's `:fields`, and the
    default locale and locales as constraints when they are literal. A default or
    list given as a function is resolved per record instead.

    It runs after the Ash transformers that add attributes, such as the one adding a
    `belongs_to` attribute, so those can be translated, and before the ones that cache
    attributes and default the accepted inputs, so the added attribute is treated as one
    the resource declared. An
    attribute named in `translates` that the resource does not define is left out here
    and reported by `AshLocalize.Translations.Verifiers.VerifyTranslations`. Another
    extension's transformer that adds an attribute to translate must declare
    `before?/1` for this one, or Spark orders the two by chance.

    """

    use Spark.Dsl.Transformer

    alias Ash.Resource.Builder
    alias Ash.Resource.Info
    alias Spark.Dsl.Transformer

    # Ash transformers that add attributes; one of those can be named in `translates`.
    @runs_after [
      Ash.Resource.Transformers.BelongsToAttribute,
      Ash.Resource.Transformers.AddPeriodAttribute,
      Ash.Resource.Transformers.ManyToManySourceAttributeOnJoinResource,
      Ash.Resource.Transformers.ManyToManyDestinationAttributeOnJoinResource
    ]

    @runs_before [
      Ash.Resource.Transformers.ValidationsAndChangesForType,
      Ash.Resource.Transformers.DefaultAccept,
      Ash.Resource.Transformers.RequireUniqueFieldNames,
      Ash.Resource.Transformers.CacheCalculations,
      Ash.Resource.Transformers.AttributesByName
    ]

    @impl Spark.Dsl.Transformer
    def before?(transformer) do
      transformer in @runs_before
    end

    @impl Spark.Dsl.Transformer
    def after?(transformer) do
      transformer in @runs_after
    end

    @impl Spark.Dsl.Transformer
    def transform(dsl) do
      translates = Transformer.get_option(dsl, [:translations], :translates, [])
      container = Transformer.get_option(dsl, [:translations], :container, :translations)
      default_locale = Transformer.get_option(dsl, [:translations], :default_locale)
      locales = Transformer.get_option(dsl, [:translations], :locales)
      base_attributes = base_attributes(dsl, translates)

      constraints = [
        fields: Enum.map(base_attributes, &field_constraint/1),
        default_locale: literal(default_locale),
        locales: literal(locales)
      ]

      with {:ok, dsl} <-
             Builder.add_new_attribute(
               dsl,
               container,
               AshLocalize.Types.Translations,
               constraints: constraints,
               public?: true,
               allow_nil?: false,
               default: %{}
             ),
           {:ok, dsl} <- add_calculations(dsl, base_attributes, container),
           {:ok, dsl} <- add_runtime_validation(dsl, default_locale, locales) do
        fields = Enum.map(base_attributes, & &1.name)
        associations = relationship_names(dsl)

        {:ok,
         define_reflection(
           dsl,
           fields,
           container,
           default_locale,
           locale_ids(locales),
           associations
         )}
      end
    end

    defp add_calculations(dsl, base_attributes, container) do
      resource = Transformer.get_persisted(dsl, :module)

      Enum.reduce_while(base_attributes, {:ok, dsl}, fn attribute, {:ok, dsl} ->
        case add_calculation(dsl, resource, attribute, container) do
          {:ok, dsl} -> {:cont, {:ok, dsl}}
          error -> {:halt, error}
        end
      end)
    end

    # `translated_<field>`, of the base attribute's type, with an optional `:locale`
    # argument.
    defp add_calculation(dsl, resource, attribute, container) do
      opts = [
        resource: resource,
        field: attribute.name,
        container: container,
        type: attribute.type,
        constraints: attribute.constraints || [],
        actor_locale: Transformer.get_option(dsl, [:translations], :actor_locale)
      ]

      with {:ok, argument} <-
             Builder.build_calculation_argument(:locale, :string, allow_nil?: true) do
        Builder.add_new_calculation(
          dsl,
          AshLocalize.Translations.Info.translated_calculation_name(attribute.name),
          attribute.type,
          {AshLocalize.Calculations.Translated, opts},
          arguments: [argument],
          constraints: attribute.constraints || [],
          public?: true
        )
      end
    end

    # A `locales` or `default_locale` function needs the changeset or the record, which
    # the type does not see, so a whole-map write is checked by a validation.
    defp add_runtime_validation(dsl, default_locale, locales) do
      if function?(default_locale) or function?(locales) do
        add_validation(dsl)
      else
        {:ok, dsl}
      end
    end

    defp add_validation(dsl) do
      with {:ok, validation} <-
             Transformer.build_entity(Ash.Resource.Dsl, [:validations], :validate,
               validation: {AshLocalize.Validations.RuntimeLocales, []},
               on: [:create, :update]
             ) do
        {:ok, Transformer.add_entity(dsl, [:validations], validation)}
      end
    end

    defp function?({_module, _function, _arguments}) do
      true
    end

    defp function?(_option) do
      false
    end

    defp base_attributes(dsl, translates) do
      translates
      |> Enum.map(&Info.attribute(dsl, &1))
      |> Enum.reject(&is_nil/1)
    end

    defp field_constraint(attribute) do
      {attribute.name, [type: attribute.type, constraints: attribute.constraints || []]}
    end

    defp relationship_names(dsl) do
      dsl
      |> Info.relationships()
      |> Enum.map(& &1.name)
    end

    # A default locale or locale list given as a function is resolved per record, so the
    # type can only check a literal one.
    defp literal({_module, _function, _arguments}) do
      nil
    end

    defp literal(value) do
      value
    end

    # `__trans__(:locales)` is a list of CLDR locale id atoms, or `nil` when the locales
    # are not known until runtime. A literal locale that is not valid is left out here
    # and reported by the verifier.
    defp locale_ids(locales) when is_list(locales) do
      Enum.flat_map(locales, &locale_id/1)
    end

    defp locale_ids(_locales) do
      nil
    end

    defp locale_id(locale) do
      case Localize.Translate.locale_id(locale) do
        {:ok, locale_id} -> [locale_id]
        {:error, _exception} -> []
      end
    end

    # The core generates the reflection, so the resource answers every key
    # `Localize.Translate` asks for, including any a later release adds.
    defp define_reflection(dsl, fields, container, default_locale, locales, associations) do
      Transformer.eval(
        dsl,
        [],
        quote do
          require Localize.Translate

          Localize.Translate.reflection(
            fields: unquote(fields),
            container: unquote(container),
            locales: unquote(locales),
            default_locale: unquote(Macro.escape(default_locale)),
            associations: unquote(associations)
          )
        end
      )
    end
  end
end
