if Code.ensure_loaded?(AshPostgres.DataLayer) and Code.ensure_loaded?(Localize.Ecto.Collation) do
  defmodule AshLocalize.Expressions.Collate do
    @moduledoc """
    An Ash custom expression, `collate/2`, that sorts and compares a string by the
    ICU collation of a locale in PostgreSQL.

    A database compares text by the collation of its column, which is rarely the
    reader's. `collate(name, "sv")` gives `name` the ICU collation PostgreSQL has
    for Swedish, so a sort puts "Ö" after "Z" as a Swedish reader expects, where a
    German sort puts "Ä" beside "A". The collation is the one
    `Localize.Ecto.Collation.collation_for/2` resolves: the nearest ICU collation
    PostgreSQL has for the locale, such as `"de-x-icu"` for `de-DE`.

    Defined only when `ash_postgres` and `localize_sql` are both dependencies.

    ## Registration

    Ash reads custom expressions from the application config when it compiles, so
    register the expression and recompile Ash (`mix deps.compile ash --force`):

        config :ash, :custom_expressions, [AshLocalize.Expressions.Collate]

    ## Sorting

        Ash.Query.sort(query, [
          {Ash.Sort.expr_sort(collate(name, "sv"), :string), :asc}
        ])

    For the reader's locale, pin the current locale:

        Ash.Query.sort(query, [
          {Ash.Sort.expr_sort(collate(name, ^Localize.get_locale()), :string), :asc}
        ])

    ## Filtering

    A comparison takes the collation of its collated side:

        Ash.Query.filter(query, collate(name, "sv") > "Z")

    ## Errors

    The expression is written in SQL for `AshPostgres.DataLayer`. The locale must
    be a value, a literal or a pinned variable, since PostgreSQL takes a collation
    by name. A locale that is not valid, a locale that is a reference or an
    expression, or another data layer makes the read return
    `{:error, %Ash.Error.Query.InvalidArgument{}}` rather than sort by another
    collation.

    The locale is always the second argument: there is no `collate/1`, because Ash
    drops the arguments beyond the first signature that matches when an expression
    has more than one.
    """

    use Ash.CustomExpression,
      name: :collate,
      arguments: [[:string, :string]]

    alias Ash.Error.Query.InvalidArgument
    alias Ash.Query.Function.Fragment
    alias Localize.Ecto.Collation

    @impl Ash.CustomExpression
    def expression(AshPostgres.DataLayer, [value, locale]) do
      case collated(value, locale) do
        {:ok, fragment} -> {:ok, fragment}
        {:error, exception} -> failure(exception.message)
      end
    end

    def expression(_data_layer, [_value, _locale]) do
      failure("collate/2 is written in SQL for AshPostgres alone")
    end

    @doc """
    Returns the expression `collate/2` writes for AshPostgres: the value with the
    ICU collation of the locale, as an Ash fragment.

    For code that builds an expression itself, such as a calculation, rather than
    writing `collate/2` in one. `value` is an Ash expression or a string; `locale`
    is a locale identifier, an atom, a string or a `Localize.LanguageTag`, known
    when the query is built.

    Returns `{:ok, fragment}`, or `{:error, %Ash.Error.Query.InvalidArgument{}}`
    when the locale is not valid or is an expression.

        iex> {:ok, fragment} = AshLocalize.Expressions.Collate.collated("Apfel", "de-DE")
        iex> fragment.arguments
        [raw: "(", expr: "Apfel", raw: ~s| COLLATE "de-x-icu")|]

        iex> {:error, exception} = AshLocalize.Expressions.Collate.collated("Apfel", "xx")
        iex> exception.message
        "the locale of collate/2 is not valid"
    """
    @spec collated(Ash.Expr.t(), Localize.locale() | String.t()) ::
            {:ok, Ash.Expr.t()} | {:error, Exception.t()}
    def collated(value, locale) do
      with {:ok, locale} <- known_locale(locale),
           {:ok, collation} <- collation(locale) do
        fragment(["? COLLATE " <> identifier(collation), value])
      end
    end

    # A locale must be known when the query is built.
    defp known_locale(locale)
         when is_binary(locale) or (is_atom(locale) and not is_nil(locale)) do
      {:ok, locale}
    end

    defp known_locale(%Localize.LanguageTag{} = locale) do
      {:ok, locale}
    end

    defp known_locale(_expression) do
      invalid_locale("the locale of collate/2 must be a value, not a reference or an expression")
    end

    # The collation is a name in the SQL, not a parameter, so it is resolved here
    # and quoted as an identifier.
    defp collation(locale) do
      case Collation.collation_for(locale) do
        {:ok, collation} -> {:ok, collation}
        {:error, _exception} -> invalid_locale("the locale of collate/2 is not valid")
      end
    end

    defp fragment(arguments) do
      case Fragment.new(arguments) do
        {:ok, fragment} ->
          {:ok, fragment}

        {:error, _reason} ->
          invalid_locale("the collation of collate/2 could not be written in SQL")
      end
    end

    # An expression that fails the query with the reason, which a data layer
    # reports as an error: answering `:unknown` would let Ash compare the strings
    # in Elixir without the collation. The message is fixed text and never repeats
    # the caller's value, since AshPostgres cannot decode an error whose message
    # holds a double quote.
    defp failure(message) do
      {:ok, expr(error(InvalidArgument, %{field: :locale, message: ^message}))}
    end

    defp invalid_locale(message) do
      {:error, InvalidArgument.exception(field: :locale, message: message)}
    end

    defp identifier(name) do
      ~s|"| <> String.replace(name, ~s|"|, ~s|""|) <> ~s|"|
    end
  end
end
