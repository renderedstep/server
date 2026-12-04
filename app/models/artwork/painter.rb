# THE ONLY THING THAT SPENDS: makes the pictures an `Artwork::Plan` chose,
# through `FalImageAgent`, and keeps each one as an `Artwork` row and a file
# under `Artwork.root`. Run by `rake art:generate` and by nothing else.
#
# THE CAP IS CHECKED BEFORE THE FIRST CALL. The bill is the list price of every
# picture and cut-out chosen (`Artwork::Plan.bill`); over the cap, nothing is
# sent at all. It is checked again before each call, so a picture that would
# take the booked total past the cap is never asked for.
#
# EVERY PAID CALL IS ON RECORD. A picture's row is written the moment fal
# answers -- endpoint, prompt, seed, request id, price -- and its file is filled
# in once the download lands; a cut-out's request id and price likewise before
# its file. A run that stops half-way leaves rows for exactly what was paid.
#
# A SECOND EXPRESSION is Seedream's edit of the person's neutral portrait --
# the uncut picture with its plain grey background, which the edit prompt
# refers to -- sent inline as a data URI so it does not depend on fal still
# holding the first picture.
class Artwork
  class Painter
    class OverCap < StandardError; end

    EXTENSIONS = { "image/png" => "png", "image/jpeg" => "jpg", "image/webp" => "webp" }.freeze

    attr_reader :spent

    def initialize(agent:, cap:, io: $stdout)
      @root = Pathname(Rails.configuration.x.art_root) # `Artwork.root`, which `file` is relative to
      @agent = agent
      @cap = BigDecimal(cap.to_s)
      @io = io
      @spent = BigDecimal("0")
    end

    # Refuses a bill over `cap`, naming both. Shared with the rake task, which
    # asks before it reads the key.
    def self.within_cap!(bill, cap)
      cap = BigDecimal(cap.to_s)
      return if bill <= cap

      raise OverCap, "The bill is #{usd(bill)}, over the cap of #{usd(cap)}. Nothing was sent."
    end

    def self.usd(amount) = format("$%.3f", amount)

    # Makes every picture in order and returns the rows.
    def paint!(pictures)
      self.class.within_cap!(Artwork::Plan.bill(pictures), @cap)

      pictures.map { |picture| paint(picture) }
    end

    private

    def paint(picture)
      input = { prompt: picture.prompt, image_size: { width: picture.width, height: picture.height }, num_images: 1 }
      source = nil
      if picture.source_key
        source = Artwork.current(picture.subject, picture.kind, Artwork::NEUTRAL)
        raise Artwork::Plan::Refused, "#{picture.key} needs its neutral portrait on this machine first" unless source&.path&.file?

        input[:image_urls] = [ data_uri(source.path) ]
      end

      made = call(picture.endpoint, input)
      image = Array(made.output["images"]).first
      artwork = Artwork.create!(subject: picture.subject, kind: picture.kind, expression: picture.expression, source: source,
                                endpoint: picture.endpoint, prompt: picture.prompt, width: picture.width, height: picture.height,
                                seed: made.output["seed"], request_id: made.request_id,
                                price: FalImageAgent::PRICES.fetch(picture.endpoint))
      url = image.is_a?(Hash) && image["url"].presence or raise FalImageAgent::Error, "#{made.request_id} answered no picture"
      artwork.update!(file: keep(picture, made.request_id, @agent.download(url)))
      say "#{picture.key} #{picture.label}: #{picture.endpoint} #{made.request_id} seed #{artwork.seed.inspect} -> #{artwork.path}"

      cut_out(picture, artwork, url) if picture.cutout
      artwork
    end

    def cut_out(picture, artwork, url)
      cut = call(FalImageAgent::REMOVE_BACKGROUND, { image_url: url })
      artwork.update!(cutout_endpoint: FalImageAgent::REMOVE_BACKGROUND, cutout_request_id: cut.request_id,
                      cutout_price: FalImageAgent::PRICES.fetch(FalImageAgent::REMOVE_BACKGROUND))
      cut_url = cut.output.dig("image", "url").presence or raise FalImageAgent::Error, "#{cut.request_id} answered no cut-out"
      artwork.update!(cutout_file: keep(picture, cut.request_id, @agent.download(cut_url)))
      say "#{picture.key} cut out: #{cut.request_id} -> #{artwork.cutout_path}"
    end

    # One paid call, refused if it would take the booked total past the cap.
    def call(endpoint, input)
      price = FalImageAgent::PRICES.fetch(endpoint)
      self.class.within_cap!(@spent + price, @cap)

      result = @agent.run(endpoint, input)
      @spent += price
      result
    end

    # Writes the bytes under `Artwork.root/<subject>/<request id>.<ext>` and
    # returns that path relative to the root.
    # The folder is the subject's image tag (`l<id>` or `c<id>`, the plan key
    # without its expression), the name fal's request id with anything but
    # word characters and hyphens replaced, so nothing fal answers can climb
    # out of `Artwork.root`.
    def keep(picture, request_id, download)
      folder = picture.key[/\A[lc]\d+/] or raise ArgumentError, "#{picture.key.inspect} is not a plan key"
      name = "#{request_id.to_s.gsub(/[^\w-]/, "_")}.#{EXTENSIONS.fetch(download.content_type, "png")}"
      directory = @root.join(folder)
      FileUtils.mkdir_p(directory)
      directory.join(name).binwrite(download.bytes)
      File.join(folder, name)
    end

    def data_uri(path)
      type = EXTENSIONS.key(path.extname.delete_prefix(".")) || "image/png"
      "data:#{type};base64,#{Base64.strict_encode64(path.binread)}"
    end

    def say(line) = @io&.puts(line)
  end
end
