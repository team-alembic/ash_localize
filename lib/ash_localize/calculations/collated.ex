defmodule AshLocalize.Calculations.Collated do
  @moduledoc """
  A calculation that sorts and compares a string attribute by the ICU collation of a
  locale.

  It is the ready-made form of `collate/2`, for a resource whose host application
  should not have to register a custom expression. `collate/2` is read from
  `config :ash, :custom_expressions` when Ash compiles, so a library built on Ash
  cannot use it for its hosts. This calculation builds the same SQL through
  `AshLocalize.Expressions.Collate.collated/2`, and needs no configuration.

      calculations do
        calculate :collated_name, :string, {AshLocalize.Calculations.Collated, field: :name} do
          argument :locale, :string, allow_nil?: true
        end
      end

  Sort and filter by it as by any calculation:

      MyApp.Media
      |> Ash.Query.sort(collated_name: {%{locale: "sv"}, :asc})
      |> Ash.Query.filter(collated_name(locale: "sv") > "Z")
      |> Ash.read!()

  The locale is resolved by `AshLocalize.Context.from_calculation/2`, the rule every
  AshLocalize calculation follows: the `:locale` argument, the query's `:locale`
  context, the actor's locale when `:actor_locale` is given, then
  `AshLocalize.default_locale/0`. So without an argument a sort follows the same
  locale as the query's translated and formatted values.

  The value takes the nearest ICU collation PostgreSQL has for the locale, as
  `collate/2` does. A locale that is not valid, or no locale at all, fails the query
  with `Ash.Error.Query.InvalidArgument` rather than sort by another collation.
  Without `localize_sql` as a dependency the value is the attribute itself, sorted by
  its column's collation.

  The calculation is written in SQL, so declare it only on an AshPostgres resource.
  Ash does not tell a calculation which data layer runs it, so unlike `collate/2` it
  cannot refuse another one: a data layer that evaluates expressions in Elixir, such
  as ETS, reads the value as `nil`.

  ## Options

    * `:field` — the string attribute to collate. Required.

    * `:actor_locale` — an actor-locale extractor, as for `AshLocalize.Context.locale/2`.

  """

  use Ash.Resource.Calculation

  import Ash.Expr

  alias Ash.Error.Query.InvalidArgument

  # `AshLocalize.Expressions.Collate` is defined only when both of its dependencies
  # are. The check is on the dependencies, which are compiled before this project, not
  # on the module, which may not be compiled yet.
  @collate? Code.ensure_loaded?(AshPostgres.DataLayer) and
              Code.ensure_loaded?(Localize.Ecto.Collation)

  @impl Ash.Resource.Calculation
  def init(opts) do
    if is_atom(opts[:field]) and not is_nil(opts[:field]) do
      {:ok, opts}
    else
      {:error, "#{inspect(__MODULE__)} needs the :field option, an attribute name"}
    end
  end

  @impl Ash.Resource.Calculation
  def expression(opts, context) do
    locale = AshLocalize.Context.from_calculation(context, actor_locale: opts[:actor_locale])
    collate(expr(^ref(opts[:field])), locale)
  end

  if @collate? do
    alias AshLocalize.Expressions.Collate

    defp collate(value, {:ok, locale}) do
      case Collate.collated(value, locale) do
        {:ok, collated} -> collated
        {:error, exception} -> failure(exception.message)
      end
    end

    defp collate(_value, {:error, :no_locale}) do
      failure("the collated sort has no locale to collate by")
    end

    # Fixed text, which never repeats the caller's value: AshPostgres cannot decode an
    # error whose message holds a double quote.
    defp failure(message) do
      expr(error(InvalidArgument, %{field: :locale, message: ^message}))
    end
  else
    defp collate(value, _locale) do
      value
    end
  end
end
