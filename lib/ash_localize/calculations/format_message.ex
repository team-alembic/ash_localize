defmodule AshLocalize.Calculations.FormatMessage do
  @moduledoc """
  A calculation that formats a stored MessageFormat 2 message in the active locale.

  The message is an attribute of type `AshLocalize.Types.Message`, or any string
  holding MF2 source. Its variables are bound from the record's own fields, named by
  the `:bindings` option, and from a `bindings` argument given when the calculation
  is loaded, which takes precedence:

      calculations do
        calculate :welcome,
                  :string,
                  {AshLocalize.Calculations.FormatMessage,
                   field: :welcome_message, bindings: [name: :display_name, count: :unread]} do
          argument :bindings, :map, allow_nil?: true
        end
      end

      MyApp.Site
      |> Ash.Query.load(welcome: %{bindings: %{"site" => "Mishka"}})
      |> Ash.read!()

  The locale is resolved by `AshLocalize.Context.from_calculation/2`, as for every
  AshLocalize calculation: a `:locale` argument when the calculation declares one, the
  query's `:locale` context, the actor's locale when `:actor_locale` is given, then
  `AshLocalize.default_locale/0`.

  A record whose message is `nil` gives `nil`. So does one whose message cannot be
  formatted, such as a row stored before the attribute was validated, or a message
  with a variable no binding supplies: the calculation never fails the read for one
  record's message.

  ## Options

    * `:field` — the attribute holding the message. Required.

    * `:bindings` — a keyword list of MF2 variable name to the field of the record
      that supplies it. Defaults to `[]`.

    * `:bidi` — the bidirectional isolation strategy, as for
      `Localize.Message.format/3`: `:default` or `:none`. Defaults to `:default`.

    * `:actor_locale` — an actor-locale extractor, as for `AshLocalize.Context.locale/2`.

  """

  use Ash.Resource.Calculation

  alias AshLocalize.Calculations.Helpers

  @impl Ash.Resource.Calculation
  def init(opts) do
    with {:ok, opts} <- Helpers.require_field(opts) do
      validate_options(opts)
    end
  end

  @impl Ash.Resource.Calculation
  def load(_query, opts, _context) do
    [opts[:field] | Keyword.values(Keyword.get(opts, :bindings, []))]
  end

  @impl Ash.Resource.Calculation
  def calculate(records, opts, context) do
    extra = argument_bindings(context)
    format_options = [bidi: Keyword.get(opts, :bidi, :default)]

    Helpers.format(records, opts, context, fn message, locale, record ->
      bindings = Map.merge(record_bindings(record, opts), extra)
      format(message, bindings, Keyword.put(format_options, :locale, locale))
    end)
  end

  defp validate_options(opts) do
    cond do
      not binding_fields?(Keyword.get(opts, :bindings, [])) ->
        {:error, "#{inspect(__MODULE__)} takes :bindings as a keyword list of name to field"}

      Keyword.get(opts, :bidi, :default) not in [:default, :none] ->
        {:error, "#{inspect(__MODULE__)} takes :bidi as :default or :none"}

      true ->
        {:ok, opts}
    end
  end

  defp binding_fields?(bindings) do
    Keyword.keyword?(bindings) and Enum.all?(bindings, fn {_name, field} -> is_atom(field) end)
  end

  defp record_bindings(record, opts) do
    opts
    |> Keyword.get(:bindings, [])
    |> Map.new(fn {name, field} -> {Atom.to_string(name), Map.get(record, field)} end)
  end

  # A `bindings` argument, when the calculation declares one, keyed as MF2 names.
  defp argument_bindings(context) do
    case Map.get(context.arguments || %{}, :bindings) do
      bindings when is_map(bindings) -> Map.new(bindings, &binding_name/1)
      _none -> %{}
    end
  end

  defp binding_name({name, value}) when is_atom(name) do
    {Atom.to_string(name), value}
  end

  defp binding_name({name, value}) do
    {name, value}
  end

  defp format(message, bindings, options) when is_binary(message) do
    case Localize.Message.format(message, bindings, options) do
      {:ok, formatted} -> formatted
      {:error, _exception} -> nil
    end
  end

  defp format(_message, _bindings, _options) do
    nil
  end
end
