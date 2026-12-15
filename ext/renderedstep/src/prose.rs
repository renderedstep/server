//! THE PROSE ROUTE: a turn's streamed prose written by a Claude model through
//! the owner's local hub, and every other call left where it was.
//!
//! Off unless the host turns it on (`TA_PROSE_ROUTE=hub`, read by
//! `ProseRoute` in app/models/prose_route.rb, which hands this file the
//! `prose` part of the models document). With it off, nothing here is built
//! and a turn's calls are exactly what they were.
//!
//! WHICH CALLS. A call that streams and carries no schema: the narration of a
//! turn, the story's ending and talk's narrator pass. Those are asked through
//! a second [`Live`] whose first model is the route's Claude model. The
//! schema'd calls (a character's reply, an arrival, a room being written, an
//! inscription), System One and the local reader stay on the first `Live`,
//! untouched. Splitting on the call rather than on the URL keeps the
//! rotation, the refusal and crisis reads, and the receipts in the engine's
//! own `Live::ask`, so a prose answer is filed under the model that wrote it.
//!
//! WHAT THE HUB IS SENT. The engine's own request body, with the route's
//! `body` merged over it: `reasoning_effort: "none"` and a `max_tokens` cap.
//! Without the first, the hub's Claude models think before they write, and
//! do it invisibly, so the first word waited 3.75 s instead of 0.3 to 0.5 s
//! (measured against the owner's own requests). The cap is a cap and not a
//! failure: an answer that reaches it ends with `finish_reason: "length"` and
//! the text written so far. Both live in Ruby (`ProseRoute.body`, where the
//! effort is `TA_PROSE_EFFORT` because Sonnet refuses `none`), so the bench's
//! Claude arm sends the same ones.
//!
//! BEHIND THE CLAUDE MODEL IS TODAY'S ROTATION, ON TODAY'S ROUTE. `Live`
//! always rotates through the app's models after the first, so a call the hub
//! failed is asked again of Mistral on OpenRouter, byte for byte today's
//! request, and is filed under Mistral's name. With no OpenRouter key there is
//! nothing to fall back to, and the failure says what the hub said.
//!
//! THE HUB'S KEY is a [`Secret`] from the moment it is read, like every other
//! key here, and goes nowhere but the `Authorization` header of the hub's own
//! address.

use renderedstep_engine::engine;
use renderedstep_engine::model::http::{Https, Options, Posted, Transport, Unreached};
use renderedstep_engine::model::route::Endpoint;
use renderedstep_engine::model::wire::error_message;
use renderedstep_engine::model::{
    Agent, Answer, Book, Call, Failure, Filed, Live, Models, Route, Secret, Unavailable, Verify,
};
use serde_json::{json, Map, Value};

/// Where the prose route sends its calls, as the models document's `prose`
/// says: the hub's chat completions URL, its key, the model, and what is
/// merged into each body. None when the document has no route.
pub struct Settings {
    pub url: String,
    pub key: Secret,
    pub model: String,
    pub body: Map<String, Value>,
}

impl Settings {
    pub fn read(prose: &Value) -> Option<Settings> {
        let url = prose["url"].as_str()?.trim().to_string();
        let model = prose["model"].as_str()?.trim().to_string();
        if url.is_empty() || model.is_empty() {
            return None;
        }
        Some(Settings {
            url,
            key: Secret::new(prose["key"].as_str().unwrap_or_default()),
            model,
            body: prose["body"].as_object().cloned().unwrap_or_default(),
        })
    }
}

/// The transport the prose `Live` posts through: the route's model goes to
/// the hub, any other model (the rotation behind it) goes where the engine
/// addressed it, unchanged, or nowhere when there is no route to go to.
pub struct Hub<T: Transport = Https> {
    url: String,
    key: Secret,
    model: String,
    body: Map<String, Value>,
    falls_back: bool,
    inner: T,
    /// Whether the hub's last answer was a 401: the credential it refused is
    /// the hub's, not the OpenRouter key the engine's message would name.
    refused: bool,
    /// What the hub last did wrong, for a failure with nothing behind it.
    failed: Option<String>,
}

impl<T: Transport> Hub<T> {
    pub fn new(settings: &Settings, falls_back: bool, inner: T) -> Hub<T> {
        Hub {
            url: settings.url.clone(),
            key: settings.key.clone(),
            model: settings.model.clone(),
            body: settings.body.clone(),
            falls_back,
            inner,
            refused: false,
            failed: None,
        }
    }

    pub fn refused(&self) -> bool {
        self.refused
    }

    pub fn failed(&self) -> Option<&str> {
        self.failed.as_deref()
    }

    #[cfg(test)]
    fn inner(&self) -> &T {
        &self.inner
    }
}

impl<T: Transport> Transport for Hub<T> {
    fn post(
        &mut self,
        endpoint: &Endpoint,
        body: &Value,
        options: &Options,
        on_line: Option<&mut (dyn FnMut(&str) + '_)>,
    ) -> Result<Posted, Unreached> {
        if body["model"].as_str() != Some(self.model.as_str()) {
            if self.falls_back {
                return self.inner.post(endpoint, body, options, on_line);
            }
            let hub = self.failed.as_deref().unwrap_or("did not answer");
            let message =
                format!("the Claude hub {hub}, and there is no OpenRouter key to fall back to");
            return Ok(Posted {
                status: 503,
                body: json!({ "error": { "message": message } }).to_string(),
            });
        }
        let mut sent = body.clone();
        if let Some(map) = sent.as_object_mut() {
            for (field, value) in &self.body {
                map.insert(field.clone(), value.clone());
            }
        }
        let hub = Endpoint {
            url: self.url.clone(),
            bearer: &self.key,
        };
        self.refused = false;
        let posted = self.inner.post(&hub, &sent, options, on_line);
        self.failed = match &posted {
            Ok(posted) if posted.success() => None,
            Ok(posted) => {
                self.refused = posted.status == 401;
                let said = serde_json::from_str::<Value>(&posted.body)
                    .ok()
                    .and_then(|body| error_message(&body));
                Some(match said {
                    Some(said) => format!("answered {}: {said}", posted.status),
                    None => format!("answered {}", posted.status),
                })
            }
            Err(unreached) => Some(format!("was not reached ({})", unreached.0)),
        };
        posted
    }
}

/// The models a turn asks when the prose route is on.
pub struct Prose<T: Transport, R: Models> {
    prose: Live<Hub<T>>,
    rest: R,
}

impl<R: Models> Prose<Https, R> {
    /// `route` is the turn's own (the OpenRouter key's, or none); `rest` is
    /// the `Live` every other call is asked through.
    pub fn new(settings: &Settings, route: &Route, rest: R) -> Prose<Https, R> {
        Prose::with_transport(settings, route, rest, Https::new())
    }
}

impl<T: Transport, R: Models> Prose<T, R> {
    pub fn with_transport(settings: &Settings, route: &Route, rest: R, inner: T) -> Prose<T, R> {
        let falls_back = !route.is_none();
        // A route the prose `Live` can address: the turn's own, so the
        // rotation behind the Claude model reaches OpenRouter as it does
        // today; or, with none, one naming the hub, which `Hub` answers
        // itself for every model but the route's.
        let route = if falls_back {
            route.clone()
        } else {
            Route::Relay {
                base_url: settings.url.clone(),
                token: settings.key.clone(),
            }
        };
        let hub = Hub::new(settings, falls_back, inner);
        Prose {
            prose: Live::with_transport(route, hub).with_model(&settings.model),
            rest,
        }
    }
}

/// Whether a call is one the prose route writes: it streams and has no schema.
pub fn writes(call: &Call, streams: bool) -> bool {
    streams && call.schema.is_none()
}

impl<T: Transport, R: Models> Models for Prose<T, R> {
    fn ask(
        &mut self,
        book: &mut Book,
        agent: &mut Agent,
        call: &Call,
        verify: Option<Verify>,
        on_chunk: Option<&mut (dyn FnMut(&str) + '_)>,
    ) -> Result<Answer, Failure> {
        if !writes(call, on_chunk.is_some()) {
            return self.rest.ask(book, agent, call, verify, on_chunk);
        }
        // A 401 ends the call without a rotation, in words that name the
        // turn's route ("your OpenRouter key"); when it was the hub that
        // refused, the words name the hub's key instead.
        match self.prose.ask(book, agent, call, verify, on_chunk) {
            Err(Failure::Unauthorized(_)) if self.prose.transport().refused() => {
                Err(Failure::Unauthorized(format!(
                    "the Claude hub refused TA_PROSE_HUB_KEY (it {}); not asking another model, because a refused credential is not fixed by a different model",
                    self.prose.transport().failed().unwrap_or("answered 401")
                )))
            }
            asked => asked,
        }
    }

    fn system_one(&self) -> bool {
        self.rest.system_one()
    }

    fn ask_questions(
        &mut self,
        book: &mut Book,
        filed: &Filed,
        state: &Value,
        questions: &Value,
    ) -> Result<Value, Unavailable> {
        self.rest.ask_questions(book, filed, state, questions)
    }

    fn local_classifier(&self) -> bool {
        self.rest.local_classifier()
    }

    fn keeps_refusals(&self) -> bool {
        self.rest.keeps_refusals()
    }

    fn classifier_weights(&self) -> Option<String> {
        self.rest.classifier_weights()
    }

    fn classifier_system_one(&self) -> bool {
        self.rest.classifier_system_one()
    }

    fn ask_classifier_questions(
        &mut self,
        book: &mut Book,
        filed: &Filed,
        state: &Value,
        questions: &Value,
    ) -> Result<Value, Unavailable> {
        self.rest
            .ask_classifier_questions(book, filed, state, questions)
    }

    fn restore(
        &mut self,
        book: &mut Book,
        agent: &mut Agent,
        system: Option<&str>,
        user: &str,
        answer: &Value,
    ) -> Result<Option<i64>, engine::Error> {
        self.rest.restore(book, agent, system, user, answer)
    }

    fn attribute(
        &mut self,
        book: &mut Book,
        agent: &Agent,
        scene: i64,
    ) -> Result<(), engine::Error> {
        self.rest.attribute(book, agent, scene)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// A transport that answers with `status` and keeps what it was sent.
    struct Kept {
        status: u16,
        sent: Vec<(String, Value)>,
    }

    impl Transport for Kept {
        fn post(
            &mut self,
            endpoint: &Endpoint,
            body: &Value,
            _options: &Options,
            _on_line: Option<&mut (dyn FnMut(&str) + '_)>,
        ) -> Result<Posted, Unreached> {
            self.sent.push((endpoint.url.clone(), body.clone()));
            Ok(Posted {
                status: self.status,
                body: if self.status == 200 {
                    String::new()
                } else {
                    r#"{"error":{"message":"no"}}"#.to_string()
                },
            })
        }
    }

    fn settings() -> Settings {
        Settings::read(&json!({
            "url": "http://127.0.0.1:8317/v1/chat/completions",
            "key": "hub-key-that-must-not-print",
            "model": "claude-haiku-5-5",
            "body": { "reasoning_effort": "none", "max_tokens": 1024 },
        }))
        .unwrap()
    }

    fn openrouter() -> Secret {
        Secret::new("openrouter-key")
    }

    fn post(hub: &mut Hub<Kept>, model: &str) -> Posted {
        let key = openrouter();
        let endpoint = Endpoint {
            url: "https://openrouter.ai/api/v1/chat/completions".into(),
            bearer: &key,
        };
        let body = json!({ "model": model, "messages": [], "stream": true });
        hub.post(&endpoint, &body, &Options::default(), None)
            .unwrap()
    }

    #[test]
    fn the_routes_model_goes_to_the_hub_with_thinking_off_and_a_cap() {
        let mut hub = Hub::new(
            &settings(),
            true,
            Kept {
                status: 200,
                sent: vec![],
            },
        );
        post(&mut hub, "claude-haiku-5-5");
        let (url, body) = &hub.inner().sent[0];
        assert_eq!(url, "http://127.0.0.1:8317/v1/chat/completions");
        assert_eq!(body["model"], "claude-haiku-5-5");
        assert_eq!(body["reasoning_effort"], "none");
        assert_eq!(body["max_tokens"], 1024);
        assert_eq!(body["stream"], true);
    }

    #[test]
    fn the_rotation_behind_it_is_todays_request_byte_for_byte() {
        let mut hub = Hub::new(
            &settings(),
            true,
            Kept {
                status: 200,
                sent: vec![],
            },
        );
        post(&mut hub, "mistralai/mistral-medium-3-5");
        let (url, body) = &hub.inner().sent[0];
        assert_eq!(url, "https://openrouter.ai/api/v1/chat/completions");
        assert_eq!(
            body,
            &json!({ "model": "mistralai/mistral-medium-3-5", "messages": [], "stream": true })
        );
    }

    #[test]
    fn with_no_openrouter_key_the_rotation_says_what_the_hub_did_and_sends_nothing() {
        let mut hub = Hub::new(
            &settings(),
            false,
            Kept {
                status: 529,
                sent: vec![],
            },
        );
        post(&mut hub, "claude-haiku-5-5");
        let posted = post(&mut hub, "mistralai/mistral-medium-3-5");
        assert_eq!(hub.inner().sent.len(), 1, "only the hub was asked");
        assert_eq!(posted.status, 503);
        assert!(posted.body.contains("the Claude hub answered 529: no"));
        assert!(posted.body.contains("no OpenRouter key to fall back to"));
    }

    #[test]
    fn a_401_from_the_hub_is_the_hubs_refusal() {
        let mut hub = Hub::new(
            &settings(),
            true,
            Kept {
                status: 401,
                sent: vec![],
            },
        );
        post(&mut hub, "claude-haiku-5-5");
        assert!(hub.refused());
        assert_eq!(hub.failed(), Some("answered 401: no"));
    }

    #[test]
    fn no_url_or_no_model_is_no_route_and_the_key_never_prints() {
        assert!(Settings::read(&Value::Null).is_none());
        assert!(Settings::read(&json!({ "url": "", "model": "m" })).is_none());
        assert!(Settings::read(&json!({ "url": "u", "model": " " })).is_none());
        let hub = Hub::new(
            &settings(),
            true,
            Kept {
                status: 200,
                sent: vec![],
            },
        );
        assert!(!format!("{:?}", hub.key).contains("hub-key-that-must-not-print"));
    }

    #[test]
    fn only_streamed_prose_is_the_routes() {
        let prose = Call::prompt("Where am I?");
        let mut schemad = Call::prompt("Hello");
        schemad.schema = Some(json!({ "name": "x", "schema": {} }));
        assert!(writes(&prose, true));
        assert!(!writes(&prose, false));
        assert!(!writes(&schemad, true));
    }
}
