defmodule AshLocalize.Types.DurationTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Types.Duration

  describe "cast_input/2" do
    test "accepts a Localize.Duration as it is" do
      duration = %Localize.Duration{month: 1, day: 2}
      assert Duration.cast_input(duration, []) == {:ok, duration}
    end

    test "rejects a string" do
      assert Duration.cast_input("P1D", []) == {:error, message: "is not a duration"}
    end

    test "rejects an Elixir Duration" do
      assert {:error, _} = Duration.cast_input(%Elixir.Duration{day: 1}, [])
    end

    test "rejects a non-duration value" do
      assert {:error, _} = Duration.cast_input(123, [])
    end

    test "passes nil through" do
      assert Duration.cast_input(nil, []) == {:ok, nil}
    end
  end

  describe "as an Ash.Type" do
    test "storage_type/1 is :interval" do
      assert Duration.storage_type([]) == :interval
    end

    test "dumps to a Postgrex.Interval of months, days and time" do
      duration = %Localize.Duration{year: 1, month: 1, day: 2, hour: 1, minute: 30}

      assert Duration.dump_to_native(duration, []) ==
               {:ok, %Postgrex.Interval{months: 13, days: 2, secs: 5400, microsecs: 0}}
    end

    test "loads a Postgrex.Interval in its normal form" do
      interval = %Postgrex.Interval{months: 13, days: 2, secs: 5400, microsecs: 0}

      assert {:ok, %Localize.Duration{year: 1, month: 1, day: 2, hour: 1, minute: 30}} =
               Duration.cast_stored(interval, [])
    end

    test "passes nil through cast_stored/2 and dump_to_native/2" do
      assert Duration.cast_stored(nil, []) == {:ok, nil}
      assert Duration.dump_to_native(nil, []) == {:ok, nil}
    end

    test "treats durations that store the same interval as equal" do
      assert Ash.Type.equal?(
               Duration,
               %Localize.Duration{minute: 90},
               %Localize.Duration{hour: 1, minute: 30}
             )

      refute Ash.Type.equal?(
               Duration,
               %Localize.Duration{minute: 90},
               %Localize.Duration{minute: 91}
             )
    end

    test "keeps days and months apart" do
      refute Ash.Type.equal?(Duration, %Localize.Duration{day: 30}, %Localize.Duration{month: 1})
    end

    test "compares by interval where Ash needs a simple comparable" do
      assert Ash.Type.simple_equality_comparable?(Duration)

      assert Ash.Type.to_simple_equality_comparable(Duration, %Localize.Duration{minute: 90}) ==
               Ash.Type.to_simple_equality_comparable(Duration, %Localize.Duration{
                 hour: 1,
                 minute: 30
               })
    end
  end
end
