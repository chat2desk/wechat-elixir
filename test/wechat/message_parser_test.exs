defmodule Wechat.MessageParserTest do
  use ExUnit.Case, async: false

  alias Wechat.Plugs.MessageParser
  alias Wechat.Utils.{MessageEncryptor, SignatureVerifier}

  @xml "<xml><Content><![CDATA[Привет & test]]></Content></xml>"

  test "parses ordinary XML" do
    assert %{body_params: %{"Content" => "Привет & test"}, halted: false} = parse("/", @xml)
  end

  test "returns HTTP 400 for malformed XML" do
    assert %{status: 400, halted: true} = parse("/", "<xml><Content>broken</xml>")
  end

  test "parses signed encrypted XML and rejects an invalid signature" do
    token = "test-token"
    appid = "test-app"
    key = Base.encode64(:binary.copy(<<42>>, 32), padding: false)

    for {name, value} <- [token: token, appid: appid, encoding_aes_key: key] do
      previous = Application.fetch_env(:wechat, name)
      Application.put_env(:wechat, name, value)

      on_exit(fn ->
        case previous do
          {:ok, old_value} -> Application.put_env(:wechat, name, old_value)
          :error -> Application.delete_env(:wechat, name)
        end
      end)
    end

    encrypted = MessageEncryptor.encrypt(@xml, appid, key)
    signature = SignatureVerifier.sign([token, "10", "20", encrypted])
    path = "/?encrypt_type=aes&timestamp=10&nonce=20&msg_signature="
    envelope = "<xml><Encrypt><![CDATA[#{encrypted}]]></Encrypt></xml>"

    assert %{body_params: %{"Content" => "Привет & test"}, halted: false} = parse(path <> signature, envelope)
    assert %{status: 400, halted: true} = parse(path <> "invalid", envelope)
  end

  defp parse(path, body) do
    Plug.Test.conn(:post, path, body)
    |> Plug.Conn.fetch_query_params()
    |> MessageParser.call([])
  end
end
