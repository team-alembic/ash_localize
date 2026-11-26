if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Calculations.Translated do
    @moduledoc """
    The `translated_<field>` calculation the extension adds for each translated
    attribute.

    It is an expression, so it can be loaded, filtered and sorted, and a data layer
    that supports expressions, such as AshPostgres, runs it in SQL; the ETS data layer
    runs the same expression in memory.

    The locale is, in order, the calculation's `:locale` argument, the query's
    `:locale` context, and `Localize.get_locale/0`. It is expanded into its CLDR
    fallback chain with `Localize.Translate.locale_chain/2`, filtered to the
    resource's literal `locales` when it has them, with the default locale kept, as
    `Localize.Translate.translate/3` filters it. The default locale is the query's
    `:default_locale` context, or the resource's default resolved by
    `Localize.Translate.default_locale/1`. A function default is called with a record
    holding just the tenant, when the resource uses attribute multitenancy and the query
    has a tenant, and with `nil` otherwise.

    The value is the first locale in the chain with a value: the base attribute for
    the default locale, the locale's translation otherwise. A `nil` value counts as
    missing, and the base attribute is the value when no locale has one, which is the
    rule `Localize.Translate.translate/3` applies in memory. Only `nil` is missing:
    `false`, `0` and `""` are values.

    On AshPostgres a string value takes the ICU collation of the requested locale,
    through `AshLocalize.Expressions.Collate.collated/2`, so a sort and a comparison
    follow that locale's rules: a Swedish sort puts "Ö" after "Z", a German one puts
    it beside "O". A requested locale that is not valid gives way to the first locale
    of the chain, then the default locale. Without `localize_sql` as a dependency,
    AshPostgres sorts by the column's own collation. Other data layers sort in memory,
    by code point.

    """

    use Ash.Resource.Calculation

    import Ash.Expr

    alias Ash.Resource.Info

    # `AshLocalize.Expressions.Collate` is defined only when both of its dependencies
    # are, so the collated clause of `collate/3` is too. The check is on the
    # dependencies, which are compiled before this project, not on the module, which
    # may not be compiled yet.
    @collate? Code.ensure_loaded?(AshPostgres.DataLayer) and
                Code.ensure_loaded?(Localize.Ecto.Collation)

    @impl Ash.Resource.Calculation
    def init(opts) do
      if Keyword.has_key?(opts, :field) and Keyword.has_key?(opts, :container) do
        {:ok, opts}
      else
        {:error, "#{inspect(__MODULE__)} needs the :field and :container options"}
      end
    end

    @impl Ash.Resource.Calculation
    def expression(opts, context) do
      resource = Keyword.fetch!(opts, :resource)
      field = Keyword.fetch!(opts, :field)
      container = Keyword.fetch!(opts, :container)
      source_context = context.source_context || %{}

      locale = requested_locale(context.arguments, source_context)
      default_locale = query_default_locale(resource, source_context, context.tenant)

      chain =
        Localize.Translate.locale_chain(locale,
          supported: resource.__trans__(:locales),
          default_locale: default_locale
        )

      type = Keyword.get(opts, :type, :string)
      cast = {type, Keyword.get(opts, :constraints, [])}

      value =
        chain
        |> Enum.reverse()
        |> Enum.reduce(expr(^ref(field)), fn locale_id, fallback ->
          value = locale_value(locale_id, default_locale, field, container, cast)
          first_present(value, fallback)
        end)

      collate(
        value,
        collation_target(resource, type),
        [locale | chain] ++ List.wrap(default_locale)
      )
    end

    # A string read by AshPostgres takes the ICU collation of the requested
    # locale, so it sorts and compares as a reader of that locale expects. A
    # locale that is not valid gives way to the first locale of the chain,
    # the one the value is read in, and then to the default locale, whose
    # value is the base attribute.
    if @collate? do
      alias AshLocalize.Expressions.Collate

      defp collate(value, :collated, [locale | rest]) do
        case Collate.collated(value, locale) do
          {:ok, collated} -> collated
          {:error, _exception} -> collate(value, :collated, rest)
        end
      end
    end

    defp collate(value, _target, _locales) do
      value
    end

    defp collation_target(resource, type) do
      if Ash.DataLayer.data_layer(resource) == AshPostgres.DataLayer and
           Ash.Type.get_type(type) == Ash.Type.String do
        :collated
      else
        :uncollated
      end
    end

    # Only nil moves the chain on: `||` would also pass over `false`, so a boolean
    # translated to false would read its base value.
    defp first_present(value, fallback) do
      expr(
        if is_nil(^value) do
          ^fallback
        else
          ^value
        end
      )
    end

    defp requested_locale(arguments, source_context) do
      Map.get(arguments || %{}, :locale) || Map.get(source_context, :locale) ||
        Localize.get_locale()
    end

    defp query_default_locale(resource, source_context, tenant) do
      case Map.fetch(source_context, :default_locale) do
        {:ok, locale} -> context_default_locale(locale)
        :error -> Localize.Translate.default_locale(default_locale_subject(resource, tenant))
      end
    end

    # A query has no record. With attribute multitenancy the tenant is a field of every
    # record, so a function default is called with a record that holds just the tenant,
    # and the same function serves records and queries. Otherwise it is called with
    # `nil`, through the resource module.
    defp default_locale_subject(resource, nil) do
      resource
    end

    defp default_locale_subject(resource, tenant) do
      case Info.multitenancy_strategy(resource) do
        :attribute ->
          attribute = Info.multitenancy_attribute(resource)
          struct(resource, [{attribute, Ash.ToTenant.to_tenant(tenant, resource)}])

        _other ->
          resource
      end
    end

    # A default locale from the query context is normalised as the resource's own
    # default is; one that is not a valid locale is no default.
    defp context_default_locale(locale) do
      case Localize.Translate.locale_id(locale) do
        {:ok, locale_id} -> locale_id
        {:error, _exception} -> nil
      end
    end

    defp locale_value(locale_id, locale_id, field, _container, _cast) do
      expr(^ref(field))
    end

    # A translation is cast to the base attribute's type, so the data layer reads it as
    # that type rather than as JSON.
    defp locale_value(locale_id, _default_locale, field, container, {type, constraints}) do
      path = [Atom.to_string(locale_id), Atom.to_string(field)]
      expr(type(get_path(^ref(container), ^path), ^type, ^constraints))
    end
  end
end
