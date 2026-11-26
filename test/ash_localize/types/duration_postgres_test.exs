defmodule AshLocalize.Types.DurationPostgresTest do
  use ExUnit.Case, async: true

  @moduletag :postgres

  alias AshLocalize.Test.{Booking, Repo}
  alias Ecto.Adapters.SQL.Sandbox

  setup tags do
    owner = Sandbox.start_owner!(Repo, shared: not tags[:async])
    on_exit(fn -> Sandbox.stop_owner(owner) end)
    :ok
  end

  test "stores a duration as an interval and loads it back" do
    {:ok, stay} = Localize.Duration.new(~D[2024-01-31], ~D[2024-03-02])
    booking = Ash.create!(Booking, %{stay: stay})

    loaded = Ash.get!(Booking, booking.id)

    assert %Localize.Duration{year: 0, month: 1, day: 2} = loaded.stay
    assert Localize.Duration.to_string(loaded.stay) == {:ok, "1 month, 2 days"}
  end

  test "loads a duration in its normal form" do
    booking = Ash.create!(Booking, %{stay: %Localize.Duration{minute: 90}})

    assert %Localize.Duration{hour: 1, minute: 30} = Ash.get!(Booking, booking.id).stay
  end

  test "stores nil" do
    booking = Ash.create!(Booking, %{stay: nil})

    assert is_nil(Ash.get!(Booking, booking.id).stay)
  end

  test "stores the interval PostgreSQL adds to a date" do
    Ash.create!(Booking, %{stay: %Localize.Duration{month: 1}})

    %{rows: [[date]]} =
      Repo.query!("SELECT (date '2024-01-31' + stay)::date FROM bookings")

    assert date == ~D[2024-02-29]
  end

  test "treats a rewrite to an equal duration as no change" do
    booking = Ash.create!(Booking, %{stay: %Localize.Duration{minute: 90}})

    changeset =
      booking
      |> Ash.reload!()
      |> Ash.Changeset.for_update(:update, %{stay: %Localize.Duration{minute: 90}})

    refute Ash.Changeset.changing_attribute?(changeset, :stay)
  end
end
