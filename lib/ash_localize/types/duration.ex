if Code.ensure_loaded?(Localize.Duration.Ecto.Type) do
  defmodule AshLocalize.Types.Duration do
    @moduledoc """
    An `Ash.Type` for a `Localize.Duration`, stored in a PostgreSQL `interval`
    column.

    A `Localize.Duration` is an amount of time in calendar units — a year, three
    months, two days — such as the one `Localize.Duration.new/2` returns between two
    dates, and the one `Localize.Duration.to_string/2` formats for a locale. An
    `interval` keeps the calendar meaning a month carries (a month is not always thirty
    days), and lets the database add the duration to a date.

    For Elixir's own `Duration`, use Ash's built-in `:duration` type. That short name
    is taken, so this type has none and is referenced by module:

        attribute :stay, AshLocalize.Types.Duration

    Defined when `localize_sql` and Postgrex are dependencies. The type is written for
    `AshPostgres.DataLayer`; casting and comparison work anywhere, but only PostgreSQL
    stores an `interval`.

    ## Normalisation

    An `interval` keeps three components — months, days and time — so the units within
    each are interchangeable: ninety minutes is stored, and loaded back, as one hour
    and thirty minutes, and thirteen months as one year and one month. Days are never
    folded into months, nor time into days, because PostgreSQL applies each component
    separately when it adds an interval to a date.

    The two forms are equal, so writing one over the other is not a change. See
    `Localize.Duration.Ecto.Type` for the conversion.

    ## Casting

    A `Localize.Duration` casts as it is. Anything else is rejected.
    """

    use Ash.Type

    alias Localize.Duration.Ecto.Type, as: EctoType

    @impl Ash.Type
    def storage_type(_constraints), do: :interval

    @impl Ash.Type
    def cast_input(nil, _constraints), do: {:ok, nil}

    def cast_input(value, _constraints) do
      case EctoType.cast(value) do
        {:ok, duration} -> {:ok, duration}
        :error -> {:error, message: "is not a duration"}
      end
    end

    @impl Ash.Type
    def cast_stored(nil, _constraints), do: {:ok, nil}
    def cast_stored(value, _constraints), do: EctoType.load(value)

    @impl Ash.Type
    def dump_to_native(nil, _constraints), do: {:ok, nil}
    def dump_to_native(value, _constraints), do: EctoType.dump(value)

    @impl Ash.Type
    def equal?(left, right), do: EctoType.equal?(left, right)

    @impl Ash.Type
    def to_simple_equality_comparable(value) do
      case EctoType.dump(value) do
        {:ok, interval} -> interval
        :error -> value
      end
    end
  end
end
