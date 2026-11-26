defmodule AshLocalize.Types.ScriptTest do
  use ExUnit.Case, async: true

  alias AshLocalize.Types.Script

  describe "cast_input/2" do
    test "accepts a script code and title-cases it" do
      assert Script.cast_input("latn", []) == {:ok, "Latn"}
    end

    test "accepts an already-canonical script code" do
      assert Script.cast_input("Cyrl", []) == {:ok, "Cyrl"}
    end

    test "accepts an atom" do
      assert Script.cast_input(:Hant, []) == {:ok, "Hant"}
    end

    test "rejects an unknown script code" do
      assert Script.cast_input("Xyzq", []) == {:error, message: "is not a valid script"}
    end

    test "rejects an empty string" do
      assert {:error, _} = Script.cast_input("", [])
    end

    test "rejects a non-string value" do
      assert {:error, _} = Script.cast_input(123, [])
    end

    test "passes nil through" do
      assert Script.cast_input(nil, []) == {:ok, nil}
    end
  end

  describe "as an Ash.Type" do
    test "storage_type/1 is :string" do
      assert Script.storage_type([]) == :string
    end

    test "round-trips through cast_stored/2 and dump_to_native/2" do
      assert Script.cast_stored("Latn", []) == {:ok, "Latn"}
      assert Script.cast_stored(nil, []) == {:ok, nil}
      assert Script.dump_to_native("Latn", []) == {:ok, "Latn"}
      assert Script.dump_to_native(nil, []) == {:ok, nil}
    end

    test "is recognised by Ash.Type.cast_input/3" do
      assert Ash.Type.cast_input(Script, "arab", []) == {:ok, "Arab"}
    end
  end
end
