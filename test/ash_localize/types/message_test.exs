defmodule AshLocalize.Types.MessageTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Test.Profile
  alias AshLocalize.Types.Message

  describe "cast_input/2" do
    test "accepts a simple message as written" do
      assert Message.cast_input("Hello {$name}", []) == {:ok, "Hello {$name}"}
    end

    test "accepts a complex message as written" do
      message = """
      .input {$count :number}
      .match $count
        one {{You have {$count} message}}
        *   {{You have {$count} messages}}
      """

      assert Message.cast_input(message, []) == {:ok, message}
    end

    test "casts a parsed message to its source" do
      {:ok, parsed} = Localize.Message.parse("Hello {$name}")
      assert Message.cast_input(parsed, []) == {:ok, "Hello {$name}"}
    end

    test "rejects a message that is not valid MF2 syntax" do
      assert {:error, error} = Message.cast_input("Hello {$name", [])
      assert error[:message] == "is not a valid MF2 message: %{detail}"
      assert error[:detail] =~ "Could not parse"
    end

    test "rejects a message that breaks the data-model rules" do
      message = """
      .input {$count :number}
      .match $count
        one {{one}}
      """

      assert {:error, error} = Message.cast_input(message, [])
      assert error[:detail] =~ "catch-all"
    end

    test "rejects a variable declared twice" do
      assert {:error, error} = Message.cast_input(".local $a = {1}\n.local $a = {2}\n{{x}}", [])
      assert error[:detail] =~ "declared more than once"
    end

    test "rejects an atom" do
      assert {:error, _} = Message.cast_input(:hello, [])
    end

    test "rejects a non-string value" do
      assert {:error, _} = Message.cast_input(123, [])
    end

    test "passes nil through" do
      assert Message.cast_input(nil, []) == {:ok, nil}
    end
  end

  describe "as an Ash.Type" do
    test "storage_type/1 is :string" do
      assert Message.storage_type([]) == :string
    end

    test "loads a stored value without parsing it" do
      assert Message.cast_stored("Hello {$name", []) == {:ok, "Hello {$name"}
      assert Message.cast_stored(nil, []) == {:ok, nil}
    end

    test "dumps a string" do
      assert Message.dump_to_native("Hello {$name}", []) == {:ok, "Hello {$name}"}
      assert Message.dump_to_native(nil, []) == {:ok, nil}
    end
  end

  describe "legacy placeholders" do
    test "rejects a Gettext %{name} placeholder by default" do
      assert Message.cast_input("Hello %{name}", []) ==
               {:error,
                message: "uses the legacy placeholder %{placeholder}; write a variable as {$name}",
                placeholder: "%{name}"}

      assert {:error, _} = Message.cast_input("{{Hello %{ first_name }!}}", [])
    end

    test "does not take a percent sign before an MF2 variable for one" do
      assert Message.cast_input("Save %{$percent}", []) == {:ok, "Save %{$percent}"}
      assert Message.cast_input("100% {$name}", []) == {:ok, "100% {$name}"}
    end

    test "warns and accepts with :warn" do
      log =
        ExUnit.CaptureLog.capture_log(fn ->
          assert Message.cast_input("Hello %{name}", legacy_placeholders: :warn) ==
                   {:ok, "Hello %{name}"}
        end)

      assert log =~ "legacy placeholder %{name}"
    end

    test "accepts silently with :allow" do
      assert Message.cast_input("Hello %{name}", legacy_placeholders: :allow) ==
               {:ok, "Hello %{name}"}
    end

    test "defaults to :reject when the constraints are initialised" do
      assert {:ok, constraints} = Ash.Type.init(Message, [])
      assert constraints[:legacy_placeholders] == :reject
      assert {:error, _} = Ash.Type.init(Message, legacy_placeholders: :maybe)
    end

    test "loads a stored legacy placeholder as it is" do
      assert Message.cast_stored("Hello %{name}", []) == {:ok, "Hello %{name}"}
    end
  end

  describe "on a resource" do
    test "stores a valid message" do
      profile =
        Profile
        |> Ash.Changeset.for_create(:create, %{greeting: "Hello {$name}"})
        |> Ash.create!()

      assert profile.greeting == "Hello {$name}"
    end

    test "fails the action with the reason a message is not valid" do
      assert {:error, %Ash.Error.Invalid{errors: [error]}} =
               Profile
               |> Ash.Changeset.for_create(:create, %{greeting: "Hello {$name"})
               |> Ash.create()

      assert error.field == :greeting
      assert error.message == "is not a valid MF2 message: %{detail}"
      assert error.vars[:detail] =~ "Could not parse"
    end

    test "fails the action naming a legacy placeholder" do
      assert {:error, error} =
               Profile
               |> Ash.Changeset.for_create(:create, %{greeting: "Hello %{name}"})
               |> Ash.create()

      assert Exception.message(error) =~
               ~s|uses the legacy placeholder "%{name}"; write a variable as {$name}|
    end
  end
end
