if Code.ensure_loaded?(Localize.Translate) do
  defmodule AshLocalize.Calculations.Translated do
    @moduledoc """
    The `translated_<field>` calculation the extension adds for each translated
    attribute.

    It is an expression, so it can be loaded, filtered and sorted, and a data layer
    that supports expressions, such as AshPostgres, runs it in SQL; the ETS data layer
    runs the same expression in memory.

    The locale is resolved by `AshLocalize.Context.from_calculation/2`, the rule the
    `Format*` calculations follow, so one query reads and formats in the same locale:
    the calculation's `:locale` argument, the query's `:locale` context, the actor's
    locale when the resource's `translations` section sets `actor_locale`, and
    `AshLocalize.default_locale/0`. The process locale set by `Localize.put_locale/1`
    is not read; copy it into the query's context upstream. When no locale resolves,
    the value is the base attribute. The locale is expanded into its CLDR
    fallback chain with `Localize.Translate.locale_chain/2`, filtered to the
    resource's literal `locales` when it has them, with the default locale kept, as
    `Localize.Translate.translate/3` filters it. The default locale is the query's
    `:default_locale` context, or the resource's default resolved by
    `Localize.Translate.default_locale/1`. A function default is called with a record
    holding just the tenant, when the resource uses attribute multitenancy and the query
    has a tenant, and with `nil` otherwise.

    A read without a tenant, such as one that bypasses multitenancy, spans tenants with
    different defaults. When the resource's `translations` section has a `tenants`
    function, the default of each tenant it returns is resolved as for a query with
    that tenant, and each row is read in the default of its own tenant attribute: the
    expression has a branch per distinct default locale, so it still filters and sorts
    in SQL. A row whose tenant is not listed is read with no default locale.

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
    alias AshLocalize.Translations.RuntimeLocales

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

      type = Keyword.get(opts, :type, :string)

      read = %{
        resource: resource,
        field: field,
        container: container,
        cast: {type, Keyword.get(opts, :constraints, [])},
        locale: requested_locale(context, Keyword.get(opts, :actor_locale))
      }

      target = collation_target(resource, type)

      case query_default_locales(resource, source_context, context.tenant) do
        {:default, default_locale} ->
          {value, chain} = read_in(read, default_locale)
          collate(value, target, [read.locale | chain] ++ List.wrap(default_locale))

        {:per_tenant, attribute, groups} ->
          {value, chain} = read_per_tenant(read, attribute, groups)
          collate(value, target, [read.locale | chain])
      end
    end

    # The value read in the requested locale for rows whose default locale is
    # `default_locale`, and the chain it walks.
    defp read_in(read, default_locale) do
      chain =
        Localize.Translate.locale_chain(read.locale,
          supported: read.resource.__trans__(:locales),
          default_locale: default_locale
        )

      value =
        chain
        |> Enum.reverse()
        |> Enum.reduce(expr(^ref(read.field)), fn locale_id, fallback ->
          value = locale_value(locale_id, default_locale, read.field, read.container, read.cast)
          first_present(value, fallback)
        end)

      {value, chain}
    end

    # A read without a tenant spans tenants, each with its own default locale. A branch
    # per default locale reads the rows of the tenants that have it; a row of any other
    # tenant is read with no default.
    defp read_per_tenant(read, attribute, groups) do
      {fallback, chain} = read_in(read, nil)

      value =
        Enum.reduce(groups, fallback, fn {default_locale, tenants}, otherwise ->
          {value, _chain} = read_in(read, default_locale)

          expr(
            if ^ref(attribute) in ^tenants do
              ^value
            else
              ^otherwise
            end
          )
        end)

      {value, chain}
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

    # The one locale rule, shared with the `Format*` calculations. With no locale at
    # all the chain is empty, so the value is the base attribute.
    defp requested_locale(context, actor_locale) do
      case AshLocalize.Context.from_calculation(context, actor_locale: actor_locale) do
        {:ok, locale} -> locale
        {:error, :no_locale} -> nil
      end
    end

    defp query_default_locales(resource, source_context, tenant) do
      case Map.fetch(source_context, :default_locale) do
        {:ok, locale} -> {:default, context_default_locale(locale)}
        :error -> resource_default_locales(resource, tenant)
      end
    end

    defp resource_default_locales(resource, nil) do
      case tenant_default_locales(resource) do
        {:ok, attribute, groups} -> {:per_tenant, attribute, groups}
        _none -> {:default, Localize.Translate.default_locale(resource)}
      end
    end

    defp resource_default_locales(resource, tenant) do
      {:default, Localize.Translate.default_locale(default_locale_subject(resource, tenant))}
    end

    # With attribute multitenancy and a `tenants` function, each tenant's default locale
    # is resolved as for a query with that tenant, and the tenants are grouped by it.
    defp tenant_default_locales(resource) do
      with :attribute <- Info.multitenancy_strategy(resource),
           {module, function, arguments} <- RuntimeLocales.option(resource, :tenants) do
        attribute = Info.multitenancy_attribute(resource)
        tenants = List.wrap(apply(module, function, arguments))
        {:ok, attribute, group_by_default_locale(resource, attribute, tenants)}
      end
    end

    defp group_by_default_locale(resource, attribute, tenants) do
      tenants
      |> Enum.flat_map(&tenant_default_locale(resource, attribute, &1))
      |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
      |> Enum.sort()
    end

    defp tenant_default_locale(resource, attribute, tenant) do
      record = struct(resource, [{attribute, tenant}])

      case Localize.Translate.default_locale(record) do
        nil -> []
        locale_id -> [{locale_id, tenant}]
      end
    end

    # A query has no record. With attribute multitenancy the tenant is a field of every
    # record, so a function default is called with a record that holds just the tenant,
    # and the same function serves records and queries. Otherwise it is called with
    # `nil`, through the resource module.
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
