require "test_helper"

# What `ProseRoute` reads off the environment, and the bench's way to the same
# hub (`RubyLLM::Providers::ClaudeHub`). The engine's half is held to its own
# Rust tests and to `RustEngineExtensionTest`, against a stand-in hub.
class ProseRouteTest < ActiveSupport::TestCase
  def with_env(values)
    saved = ENV.to_h.slice(*values.keys)
    values.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
    yield
  ensure
    values.each_key { |key| ENV.delete(key) }
    ENV.update(saved)
  end

  test "off unless the route is hub, and nothing in the document when off" do
    assert_not ProseRoute.on?
    assert_nil ProseRoute.document
    with_env("TA_PROSE_ROUTE" => "off") { assert_nil ProseRoute.document }
    with_env("TA_PROSE_ROUTE" => " ") { assert_nil ProseRoute.document }
  end

  test "a route by a name the app does not have is refused, not read as off" do
    with_env("TA_PROSE_ROUTE" => "claude") do
      error = assert_raises(ProseRoute::Unknown) { ProseRoute.document }
      assert_equal "TA_PROSE_ROUTE=claude is not a prose route: set it to hub, or unset it", error.message
    end
  end

  test "on, the document names the hub's chat completions, the key, the model and what every body carries" do
    with_env("TA_PROSE_ROUTE" => "hub", "TA_PROSE_HUB_KEY" => "hub-test") do
      assert_equal({ url: "http://127.0.0.1:8317/v1/chat/completions", key: "hub-test", model: "claude-haiku-5-5",
                     body: { reasoning_effort: "none", max_tokens: ProseRoute::MAX_TOKENS } }, ProseRoute.document)
    end
    with_env("TA_PROSE_ROUTE" => "hub", "TA_PROSE_MODEL" => "claude-sonnet-5-5",
             "TA_PROSE_HUB_URL" => "http://127.0.0.1:9999/v1/") do
      document = ProseRoute.document
      assert_equal [ "http://127.0.0.1:9999/v1/chat/completions", "claude-sonnet-5-5", nil ],
                   document.values_at(:url, :model, :key), "no key still goes to the hub, which refuses it"
    end
  end

  # Sonnet 5.5 refuses `none` through the hub, so the effort is a setting, and
  # one the hub does not read is refused rather than sent.
  test "the effort is none unless TA_PROSE_EFFORT names one the hub reads" do
    assert_equal({ reasoning_effort: "none", max_tokens: ProseRoute::MAX_TOKENS }, ProseRoute.body)
    with_env("TA_PROSE_EFFORT" => "low") { assert_equal "low", ProseRoute.body[:reasoning_effort] }
    with_env("TA_PROSE_EFFORT" => "off") do
      error = assert_raises(ProseRoute::Unknown) { ProseRoute.body }
      assert_equal "TA_PROSE_EFFORT=off is not an effort the hub reads: one of none, minimal, low, medium, high",
                   error.message
    end
  end

  # THE BENCH'S DOOR: a `BaseAgent` call on the `claude_hub` provider posts to
  # the hub with its key and `ProseRoute.body`, as play does.
  test "a BaseAgent call on the claude_hub provider carries the hub's key and the route's body" do
    posted = Queue.new
    hub = TCPServer.new("127.0.0.1", 0)
    answering = Thread.new do
      client = hub.accept
      head = +""
      head << client.gets until head.end_with?("\r\n\r\n")
      posted << { line: head.lines.first.split[0, 2].join(" "), authorization: head[/^authorization: (.*?)\r$/i, 1],
                  body: JSON.parse(client.read(head[/content-length: (\d+)/i, 1].to_i)) }
      body = { id: "x", model: "claude-haiku-5-5", choices: [ { message: { role: "assistant", content: "Grey light." },
                                                                finish_reason: "stop" } ],
               usage: { prompt_tokens: 5, completion_tokens: 3 } }.to_json
      client.write("HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: #{body.bytesize}\r\n" \
                   "Connection: close\r\n\r\n#{body}")
      client.close
    end

    with_env("TA_PROSE_HUB_URL" => "http://127.0.0.1:#{hub.addr[1]}/v1", "TA_PROSE_HUB_KEY" => "hub-test",
             "TA_PROSE_EFFORT" => "low") do
      agent = BaseAgent.new("Narrate.", model_options: [ { provider: :claude_hub, model: "claude-sonnet-5-5",
                                                           assume_model_exists: true } ])
      assert_equal "Grey light.", agent.ask("Where am I?").content
    end

    request = posted.pop
    assert_equal "POST /v1/chat/completions", request[:line]
    assert_equal "Bearer hub-test", request[:authorization]
    assert_equal [ "claude-sonnet-5-5", "low", ProseRoute::MAX_TOKENS ],
                 request[:body].values_at("model", "reasoning_effort", "max_tokens")
  ensure
    answering&.kill
    hub&.close
  end
end
