require "test_helper"
require "open3"
require "tmpdir"
require "json"

# A SHEET IS READ WHOLE ON A PHONE'S PAGE (the layout's `html.paged` rules).
#
# A playtest at 375px found the ending offer split across two pages -- its
# heading alone at the foot of one, its goals and question over the page --
# and after a blow the newest page held only the tail of the fight sheet. This
# lays out a turn of prose and a sheet under it in headless Chrome, against the
# layout's real stylesheet, with the column the reader sets (one page wide),
# and reads where the browser put the sheet. `reader_controller_test.rb` says
# why this is a browser and not arithmetic.
class PagedSheetTest < ActiveSupport::TestCase
  LAYOUT = Rails.root.join("app/views/layouts/application.html.erb")
  PROSE = ([ "The lamp gutters and the row is quiet. " * 5 ] * 4).join("\n\n").freeze

  setup do
    @chrome = %w[chromium chromium-browser google-chrome].lazy.map { |c| `command -v #{c} 2>/dev/null`.strip }.find(&:present?)
    skip "no headless Chrome on this machine" unless @chrome
  end

  test "a sheet that would start at the foot of a page goes on to the next one whole" do
    result = run_harness
    assert_equal 0, result["turnPage"], "the turn should open the book: #{result}"
    assert_equal 1, result["sheetFragments"], "the sheet was split across pages: #{result}"
    assert_equal 1, result["sheetPage"], "the sheet should start the next page: #{result}"
  end

  private

  def run_harness
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "index.html"), harness)

      out, err, status = Open3.capture3(@chrome, "--headless", "--no-sandbox", "--disable-gpu", "--hide-scrollbars",
        "--window-size=375,667", "--virtual-time-budget=2000", "--dump-dom", "file://#{dir}/index.html")
      assert status.success?, err
      raw = out[/data-result="([^"]*)"/, 1]
      assert raw, "harness reported nothing: #{err.lines.last(5).join}"
      result = JSON.parse(CGI.unescapeHTML(raw))
      flunk "harness failed: #{result['error']}" if result["error"]
      result
    end
  end

  def stylesheet
    LAYOUT.read[%r{<style>\s*:root \{ color-scheme: dark; \}.*?</style>}m].tap do |css|
      assert css, "could not find the layout's stylesheet"
    end
  end

  def harness
    goals = (1..4).map { |n| "<li>Goal #{n}: go down the stair and come back with the lamp.</li>" }.join
    <<~HTML
      <!doctype html>
      <html class="paged">
      <meta name="viewport" content="width=device-width,initial-scale=1">
      #{stylesheet}
      <body>
      <main>
        <div class="reader">
          <div id="turn_log">
            <div class="reader-pages">
              <div class="reader-flow" id="flow">
                <div class="log"><div class="entry" id="turn"><p class="command">&gt; go into the shrine</p><div class="turn" id="prose" style="overflow: hidden">#{PROSE}</div></div></div>
                <div class="sheet ending-offer" id="sheet">
                  <p class="sheet-lead">You have met every goal of “Marked”:</p>
                  <ul class="sheet-goals">#{goals}</ul>
                  <h3 class="sheet-prompt">End the story here?</h3>
                  <div class="sheet-actions"><form><input type="submit" value="End the story"></form><form><input type="submit" value="Not yet"></form></div>
                </div>
              </div>
            </div>
            <div class="reader-dock"><form><input type="text"><input type="submit" value="Go"></form></div>
          </div>
        </div>
      </main>
      <script>
        const out = {}
        try {
          const flow = document.getElementById("flow")
          const width = flow.clientWidth
          flow.style.columnWidth = `${width}px`
          // The turn ends half a sheet above the page's foot, so the sheet
          // fits a page but not what is left of this one.
          const sheetHeight = document.getElementById("sheet").getBoundingClientRect().height
          document.getElementById("prose").style.height = `${flow.clientHeight - sheetHeight / 2 - 80}px`
          out.sheetHeight = sheetHeight
          const stride = width + (parseFloat(getComputedStyle(flow).columnGap) || 0)
          const page = (element) => Math.floor((element.getClientRects()[0].left - flow.getBoundingClientRect().left + 2) / stride)
          const sheet = document.getElementById("sheet")
          out.turnPage = page(document.getElementById("turn"))
          out.sheetPage = page(sheet)
          out.sheetFragments = new Set([ ...sheet.getClientRects() ].map((rect) => Math.round(rect.left))).size
          out.pageHeight = flow.clientHeight
          out.turnHeight = document.getElementById("turn").getBoundingClientRect().height
        } catch (error) {
          out.error = String(error && error.stack || error)
        }
        document.body.dataset.result = JSON.stringify(out)
      </script>
      </body>
      </html>
    HTML
  end
end
