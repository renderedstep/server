# THE OWNER'S LOCAL CLAUDE HUB, as a RubyLLM provider, so a `BaseAgent` call
# can be pointed at it -- which only the bench's `claude_hub:` arm does
# (`Eval::Classifier::Arm`). Play reaches the hub through the engine instead
# (`ProseRoute`, `ext/renderedstep/src/prose.rs`). Registered before
# `configure` below, and reading `ProseRoute` only when a request is made, so
# nothing here holds a reloadable constant across a reload.
module RubyLLM
  module Providers
    class ClaudeHub < Provider
      # The hub's chat completions, with `ProseRoute::BODY` on every request:
      # the same thinking-off and cap the engine sends in play.
      class ChatCompletions < Protocols::ChatCompletions
        def render_payload(...) = super.merge(::ProseRoute::BODY)
      end

      protocol :chat_completions, ChatCompletions

      def api_base = ::ProseRoute.url

      def headers = { "Authorization" => "Bearer #{::ProseRoute.key}" }

      def self.configuration_options = []
    end
  end
end
RubyLLM::Provider.register :claude_hub, RubyLLM::Providers::ClaudeHub

RubyLLM.configure do |config|
  config.openrouter_api_key = ENV["OPENROUTER_API_KEY"]
  config.default_model = "mistralai/mistral-medium-3-5"

  config.ollama_api_base = "http://127.0.0.1:11434/v1"

  # RubyLLM defaults to 120s. Local models generating several paragraphs of
  # schema-constrained output routinely run past that on CPU, and the resulting
  # Net::ReadTimeout looks exactly like a broken model. Generous here; hosted
  # models return long before it matters.
  config.request_timeout = ENV.fetch("LLM_REQUEST_TIMEOUT", 600).to_i
end
