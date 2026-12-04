# The one way into fal's image models, and the third named door for a model
# call beside `BaseAgent` (chats) and `SystemOneAgent` (typed questions). It is
# neither of those: it sends an image model's input and gets back pictures, so
# it is its own provider file and nothing else calls fal.
#
# WHAT IT IS FOR: the pictures of the Ren'Py export (`Artwork`), and only when
# `rake art:generate` runs. No page view, turn, job or test reaches fal. The
# play loop never paints anything.
#
# A PLAIN HTTP CLIENT FOR FAL'S QUEUE API, no gem:
#
#   1. POST https://queue.fal.run/<endpoint> with the model's input as JSON and
#      `Authorization: Key <key>`; fal answers a request id, a status URL and a
#      response URL.
#   2. GET the status URL until it says COMPLETED.
#   3. GET the response URL: the model's output, holding the picture's URL.
#   4. GET that URL, without the key, for the picture's bytes.
#
# THE KEY IS READ FROM 1PASSWORD AT RUN TIME (`.key_from_1password`), by the
# generate task and by nothing else. It is never in an env file, never printed,
# never logged and never written to a row; `#inspect` hides it, and it is sent
# only to the queue's own host, so a status or response URL naming another
# host cannot carry it away.
#
# THE PRICES ARE FAL'S LIST PRICES (`PRICES`), flat per picture, read from each
# model's page when they were approved. A bill is the count times the list
# price, worked out before anything is sent (`Artwork::Plan`); a changed price
# is a deliberate edit here, never something read back from fal.
#
# A TEST CAN NEVER REACH FAL: in the test environment the real queue address is
# refused outright, and the suite points the agent at a fake fal server on
# 127.0.0.1 instead (test/agents/fal_image_agent_test.rb).
class FalImageAgent
  QUEUE = "https://queue.fal.run".freeze

  # The approved models. Seedream v4 paints every portrait and background, its
  # edit endpoint a second expression from a first portrait, and Bria cuts a
  # person out of their plain background. The safety checker is left at fal's
  # default: no input here names it.
  TEXT_TO_IMAGE = "fal-ai/bytedance/seedream/v4/text-to-image".freeze
  EDIT = "fal-ai/bytedance/seedream/v4/edit".freeze
  REMOVE_BACKGROUND = "fal-ai/bria/background/remove".freeze

  # USD per picture, as fal states it: Seedream v4 "$0.03 per images", Bria
  # "$0.018 per image without a prompt".
  PRICES = {
    TEXT_TO_IMAGE => BigDecimal("0.03"),
    EDIT => BigDecimal("0.03"),
    REMOVE_BACKGROUND => BigDecimal("0.018")
  }.freeze

  # Where the key lives: the `credential` field of the item "fal" in the Mate
  # vault, read with the service account token kept in this file.
  OP_REFERENCE = "op://Mate/fal/credential".freeze
  OP_TOKEN_FILE = "~/.config/op/service-account-token".freeze

  OPEN_TIMEOUT = 10
  READ_TIMEOUT = 120

  class Error < StandardError; end

  # What one call answered: fal's request id and the model's output.
  Result = Data.define(:request_id, :output)

  # A picture's bytes and the type it was served as.
  Download = Data.define(:bytes, :content_type)

  # Runs `op read` with the service account token and returns the key. Neither
  # the token nor the key is printed; a failure names the exit status and op's
  # own first line of complaint, which never holds the secret.
  def self.key_from_1password(op: "op", token_file: File.expand_path(OP_TOKEN_FILE))
    raise Error, "no 1Password service account token at #{token_file}" unless File.file?(token_file)

    token = File.read(token_file).strip
    key, complaint, status = Open3.capture3({ "OP_SERVICE_ACCOUNT_TOKEN" => token }, op, "read", "--no-newline", OP_REFERENCE)
    raise Error, "1Password would not read #{OP_REFERENCE} (exit #{status.exitstatus}): #{complaint.lines.first.to_s.strip}" unless status.success?

    key = key.strip
    raise Error, "1Password answered an empty #{OP_REFERENCE}" if key.empty?

    key
  rescue Errno::ENOENT => e
    raise Error, "cannot run 1Password's `op`: #{e.message}"
  end

  attr_reader :queue

  def initialize(key:, queue: QUEUE, poll: 1.0, wait: 600)
    raise Error, "no fal key" if key.blank?
    raise Error, "the test suite may not reach fal; point the agent at a fake queue" if Rails.env.test? && queue == QUEUE

    @key = key
    @queue = URI(queue)
    @poll = poll
    @wait = wait
  end

  # The key is never part of what an error or a console shows.
  def inspect = "#<#{self.class.name} queue=#{queue}>"

  # Sends `input` to `endpoint` through the queue and waits for the output.
  def run(endpoint, input)
    submitted = json(request(:post, "#{queue.to_s.chomp("/")}/#{endpoint}", body: input), "submitting to #{endpoint}")
    request_id = submitted["request_id"].presence or raise Error, "fal answered no request id for #{endpoint}"

    wait_for(submitted.fetch("status_url"), request_id)
    response = request(:get, submitted.fetch("response_url"))
    output = json(response, "the result of #{request_id}")
    Result.new(request_id: request_id, output: output)
  rescue KeyError => e
    raise Error, "fal's answer for #{endpoint} lacked #{e.key}"
  end

  # The picture at `url`, fetched without the key.
  def download(url, redirects: 3)
    response = request(:get, url, authorized: false)
    if response.is_a?(Net::HTTPRedirection) && redirects.positive?
      return download(URI.join(url, response["location"]).to_s, redirects: redirects - 1)
    end
    raise Error, "fetching a picture answered #{response.code} #{response.message}" unless response.is_a?(Net::HTTPSuccess)

    Download.new(bytes: response.body.b, content_type: response["content-type"].to_s.split(";").first.to_s.strip)
  end

  private

  def wait_for(status_url, request_id)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + @wait
    loop do
      status = json(request(:get, status_url), "the status of #{request_id}")
      case status["status"]
      when "COMPLETED"
        raise Error, "#{request_id} failed: #{status["error"]}" if status["error"].present?

        return
      when "IN_QUEUE", "IN_PROGRESS"
        if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
          raise Error, "#{request_id} was not done after #{@wait}s; it may still finish and be charged"
        end

        sleep(@poll)
      else
        raise Error, "#{request_id} has a status fal does not document: #{status["status"].inspect}"
      end
    end
  end

  def request(method, url, body: nil, authorized: true)
    uri = URI(url)
    raise Error, "not an http address: #{url}" unless uri.is_a?(URI::HTTP)

    request = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    if authorized
      unless [ uri.scheme, uri.host, uri.port ] == [ queue.scheme, queue.host, queue.port ]
        raise Error, "fal named #{uri.host} for a queue call; the key goes to #{queue.host} only"
      end

      request["Authorization"] = "Key #{@key}"
    end
    if body
      request["Content-Type"] = "application/json"
      request.body = JSON.generate(body)
    end

    Net::HTTP.start(uri.hostname, uri.port, use_ssl: uri.scheme == "https",
                                            open_timeout: OPEN_TIMEOUT, read_timeout: READ_TIMEOUT) do |http|
      http.request(request)
    end
  rescue Timeout::Error, SystemCallError, SocketError, OpenSSL::SSL::SSLError, IOError => e
    raise Error, "#{e.class} talking to #{uri&.host}: #{e.message}"
  end

  def json(response, what)
    unless response.is_a?(Net::HTTPSuccess)
      detail = (JSON.parse(response.body.to_s)["detail"] rescue nil)
      raise Error, "#{what}: fal answered #{response.code} #{response.message}#{": #{detail.to_s.first(300)}" if detail.present?}"
    end

    body = JSON.parse(response.body.to_s)
    raise Error, "#{what}: fal answered #{body.class} rather than an object" unless body.is_a?(Hash)

    body
  rescue JSON::ParserError
    raise Error, "#{what}: fal answered something that is not JSON"
  end
end
