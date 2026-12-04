require "test_helper"

# fal's queue API as `FalImageAgent` speaks it, against a fake fal server on
# 127.0.0.1 (test/support/fake_fal.rb). Nothing here reaches fal.
class FalImageAgentTest < ActiveSupport::TestCase
  KEY = "test-key-not-a-secret".freeze

  setup { @fal = FakeFal.new }
  teardown { @fal.stop }

  def agent = FalImageAgent.new(key: KEY, queue: @fal.url, poll: 0)

  test "a call submits the input with the key, polls until done and reads the output" do
    result = agent.run(FalImageAgent::TEXT_TO_IMAGE, { prompt: "a room", image_size: { width: 1920, height: 1080 } })

    assert_equal "req-1", result.request_id
    assert_equal FakeFal::SEED, result.output["seed"]
    assert_equal "#{@fal.url}/files/req-1.png", result.output.dig("images", 0, "url")

    submitted = @fal.submissions.sole
    assert_equal "/#{FalImageAgent::TEXT_TO_IMAGE}", submitted.path
    assert_equal({ "prompt" => "a room", "image_size" => { "width" => 1920, "height" => 1080 } }, submitted.body)
    assert_equal "application/json", submitted.headers["content-type"]
    assert_equal %W[POST GET GET GET], @fal.requests.map(&:method), "submit, two status polls, the result"
    assert(@fal.requests.all? { |request| request.headers["authorization"] == "Key #{KEY}" })
  end

  test "a picture is fetched without the key" do
    download = agent.download("#{@fal.url}/files/req-1.png")

    assert_equal "image/png", download.content_type
    assert download.bytes.start_with?("\x89PNG".b)
    assert_nil @fal.requests.sole.headers["authorization"]
  end

  test "an error from fal is an Error naming its status and detail" do
    @fal.fail_next("422 Unprocessable Entity", "image_size is too small")

    error = assert_raises(FalImageAgent::Error) { agent.run(FalImageAgent::TEXT_TO_IMAGE, { prompt: "x" }) }
    assert_match(/422.*image_size is too small/, error.message)
  end

  test "the key is sent to the queue's own host and nowhere else" do
    elsewhere = FalImageAgent.new(key: KEY, queue: "http://127.0.0.2:9", poll: 0)

    error = assert_raises(FalImageAgent::Error) { elsewhere.send(:request, :get, "#{@fal.url}/requests/req-1/status") }
    assert_match(/the key goes to 127.0.0.2 only/, error.message)
    assert_empty @fal.requests
  end

  test "the key is in no inspection and no error" do
    assert_no_match(/#{KEY}/o, agent.inspect)
    @fal.fail_next("401 Unauthorized", "bad key")
    error = assert_raises(FalImageAgent::Error) { agent.run(FalImageAgent::TEXT_TO_IMAGE, { prompt: "x" }) }
    assert_no_match(/#{KEY}/o, error.message)
  end

  test "the test suite cannot point the agent at fal itself" do
    error = assert_raises(FalImageAgent::Error) { FalImageAgent.new(key: KEY) }
    assert_match(/may not reach fal/, error.message)
  end

  test "the key is read from 1Password with the service account token and nothing is printed" do
    Dir.mktmpdir do |dir|
      token = File.join(dir, "token")
      File.write(token, "service-token\n")
      op = File.join(dir, "op")
      File.write(op, <<~SH)
        #!/bin/sh
        [ "$OP_SERVICE_ACCOUNT_TOKEN" = "service-token" ] || { echo "[ERROR] no token" >&2; exit 1; }
        [ "$*" = "read --no-newline #{FalImageAgent::OP_REFERENCE}" ] || { echo "[ERROR] asked $*" >&2; exit 2; }
        printf 'fal-key-from-op'
      SH
      File.chmod(0o755, op)

      out, err = capture_subprocess_io { assert_equal "fal-key-from-op", FalImageAgent.key_from_1password(op: op, token_file: token) }
      assert_empty out
      assert_empty err

      File.write(token, "wrong")
      error = assert_raises(FalImageAgent::Error) { FalImageAgent.key_from_1password(op: op, token_file: token) }
      assert_match(/exit 1.*no token/, error.message)

      missing = assert_raises(FalImageAgent::Error) { FalImageAgent.key_from_1password(op: op, token_file: File.join(dir, "none")) }
      assert_match(/no 1Password service account token/, missing.message)
    end
  end
end
