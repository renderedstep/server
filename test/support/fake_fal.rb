# A FAKE FAL SERVER on 127.0.0.1, so `FalImageAgent` is tested over real HTTP
# with no network and no spend. It speaks the queue API's shape:
#
#   POST /<endpoint>                 -> request id, status URL, response URL
#   GET  /requests/<id>/status       -> IN_PROGRESS once, then COMPLETED
#   GET  /requests/<id>              -> the model's output: Seedream's `images`
#                                       and `seed`, or Bria's `image`
#   GET  /files/<name>               -> a picture's bytes, served as PNG
#
# Every request is kept in `requests` -- method, path, headers, parsed body --
# so a test can say what was sent, and with which key. `fail_next` makes the
# next submission answer an HTTP error instead.
class FakeFal
  SEED = 4242

  Request = Data.define(:method, :path, :headers, :body)

  attr_reader :requests

  def initialize
    @server = TCPServer.new("127.0.0.1", 0)
    @requests = []
    @polled = Hash.new(0)
    @submitted = {}
    @failure = nil
    @lock = Mutex.new
    @thread = Thread.new { loop { serve(@server.accept) } }
  end

  def url = "http://127.0.0.1:#{@server.addr[1]}"

  def fail_next(status, detail) = (@failure = [ status, detail ])

  def submissions = requests.select { |request| request.method == "POST" }

  def stop
    @thread.kill
    @server.close
  end

  private

  def serve(client)
    method, path = client.gets.to_s.split
    headers = {}
    while (line = client.gets) && line != "\r\n"
      name, value = line.split(":", 2)
      headers[name.downcase] = value.strip
    end
    raw = client.read(headers["content-length"].to_i)
    body = raw.to_s.empty? ? nil : JSON.parse(raw)
    @lock.synchronize { @requests << Request.new(method:, path:, headers:, body:) }

    status, type, payload = answer(method, path)
    client.write("HTTP/1.1 #{status}\r\nContent-Type: #{type}\r\nContent-Length: #{payload.bytesize}\r\n" \
                 "Connection: close\r\n\r\n")
    client.write(payload)
  ensure
    client.close
  end

  def answer(method, path)
    if method == "POST"
      if @failure
        status, detail = @failure
        @failure = nil
        return [ status, "application/json", { detail: detail }.to_json ]
      end

      id = "req-#{@submitted.size + 1}"
      @submitted[id] = path.delete_prefix("/")
      return json(request_id: id, status_url: "#{url}/requests/#{id}/status", response_url: "#{url}/requests/#{id}")
    end

    case path
    when %r{\A/requests/([\w-]+)/status\z}
      @polled[$1] += 1
      json(status: @polled[$1] > 1 ? "COMPLETED" : "IN_PROGRESS")
    when %r{\A/requests/([\w-]+)\z}
      json(output($1, @submitted.fetch($1)))
    when %r{\A/files/([\w.-]+)\z}
      [ "200 OK", "image/png", "\x89PNG fake #{$1}".b ]
    else
      [ "404 Not Found", "application/json", { detail: "no such path" }.to_json ]
    end
  end

  def output(id, endpoint)
    if endpoint == FalImageAgent::REMOVE_BACKGROUND
      { image: { url: "#{url}/files/#{id}-cut.png", content_type: "image/png" } }
    else
      { images: [ { url: "#{url}/files/#{id}.png", content_type: "image/png" } ], seed: SEED }
    end
  end

  def json(payload) = [ "200 OK", "application/json", payload.to_json ]
end

# `Artwork.root` pointed at a fresh temporary folder for each test, so no test
# reads or writes the pictures in storage/art. `keep_picture` writes a kept
# file where a row says it is.
module TemporaryArtRoot
  extend ActiveSupport::Concern

  included do
    setup do
      @art_root_was = Rails.configuration.x.art_root
      Rails.configuration.x.art_root = Dir.mktmpdir("art")
    end

    teardown do
      FileUtils.rm_rf(Rails.configuration.x.art_root)
      Rails.configuration.x.art_root = @art_root_was
    end
  end

  def keep_picture(relative, bytes = "\x89PNG kept #{relative}".b)
    path = Artwork.root.join(relative)
    FileUtils.mkdir_p(path.dirname)
    File.binwrite(path, bytes)
    path
  end
end
