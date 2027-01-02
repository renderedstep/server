//! THE RUST ENGINE AS A RUBY EXTENSION, and nothing more than the crossing.
//!
//! `Playthrough::RustEngine` (app/models/playthrough/rust_engine.rb) hands
//! over a whole turn -- the database file, the game, the line, its request
//! token, where model calls go, and a block for prose -- and gets back one
//! JSON document: what the turn left, or the error it ended in.
//! `Playthrough::Requests` (app/models/playthrough/requests.rb) asks for the
//! engine's data and the requests it builds, for the benches and the Ruby
//! reference loop (see "the benches", below).
//! Every rule, every write and every model call is the engine's
//! (`renderedstep_engine::engine::Engine`); every decision about what the
//! player is told, and whether the Ruby engine plays the line instead, is
//! Ruby's. This file only carries values across.
//!
//! THREE THINGS NEVER CROSS:
//!
//! - A PANIC. The engine catches its own (`Error::Panicked`), and every entry
//!   point here runs inside `catch_unwind` as well, so a bug in this file is
//!   an error document too. A Rust panic that reached Ruby would arrive as a
//!   `fatal`, which nothing can rescue.
//! - A RUBY EXCEPTION THROUGH RUST FRAMES. The prose block is called through
//!   magnus, which protects the call; an exception it raises is kept, no more
//!   prose is delivered, and it is raised again once the engine has returned.
//! - A CREDENTIAL. A key arrives inside the models document and becomes a
//!   `model::Secret` at once, which has no `Display` and a redacted `Debug`;
//!   no error document quotes the request.
//!
//! THE TURN RUNS WITHOUT THE GVL. A turn waits on model calls for seconds, and
//! a worker process runs several jobs on threads of one interpreter: holding
//! the lock that long would stop every other thread in it, the queue's
//! heartbeat included. So `submit` and `play` release it for the engine's
//! work, and take it back only to hand the block a chunk of prose. Nothing
//! that runs without it touches a Ruby object. It registers no unblocking
//! function, so a signal or `Thread#raise` waits for the turn to finish rather
//! than stopping it halfway through a write.

use magnus::value::BoxValue;
use magnus::{block::Proc, function, prelude::*, Error as RubyError, Ruby};
use renderedstep_engine::arrival::Arrival;
use renderedstep_engine::engine::{self, Engine};
use renderedstep_engine::glance::{self as glanced, Glance};
use renderedstep_engine::intent::Intent;
use renderedstep_engine::model::system_one::SystemOne;
use renderedstep_engine::model::{
    Agent, Answer, Book, Call, Failure, Filed, Live, Models, Replay, Reply, Route, Secret,
    Unavailable, Verify,
};
use renderedstep_engine::moment::{Direction, Handled, Moment};
use renderedstep_engine::narrates::{Consent, Revise};
use renderedstep_engine::outcome::{Outcome, State};
use renderedstep_engine::playthrough::{Game, Mode};
use renderedstep_engine::records::Records;
use renderedstep_engine::room::{Record, Room};
use renderedstep_engine::store::SCHEMA_VERSION;
use renderedstep_engine::turn::room_of;
use renderedstep_engine::turn::{Fixed, Report, Turned};
use renderedstep_engine::{cascade, classifier, dialogue, memory, narration, revisit, volition};
use serde_json::{json, Map, Value};
use std::ffi::c_void;
use std::panic::{self, AssertUnwindSafe};
use std::path::Path;
use std::ptr;

mod prose;

#[magnus::init]
fn init(ruby: &Ruby) -> Result<(), RubyError> {
    let module = ruby.define_module("RenderedStep")?;
    module.const_set("SCHEMA_VERSION", SCHEMA_VERSION)?;
    module.const_set("ACT_LINE", renderedstep_engine::turn::chooser::LINE)?;
    module.define_module_function("submit", function!(submit, 5))?;
    module.define_module_function("play", function!(play, 4))?;
    module.define_module_function("glance", function!(glance, 2))?;
    module.define_module_function("scaffold", function!(scaffold, 0))?;
    module.define_module_function("sqlite_version", function!(sqlite_version, 0))?;
    module.define_module_function("data", function!(data, 0))?;
    module.define_module_function("request", function!(request, 3))?;
    module.define_module_function("read_line", function!(read_line, 5))?;
    module.define_module_function("submit_fixed", function!(submit_fixed, 6))?;
    module.define_module_function("act", function!(act, 5))?;
    module.define_module_function("facts_card", function!(facts_card, 3))?;
    module.define_module_function("write_paragraph", function!(write_paragraph, 5))?;
    module.define_module_function("revise_paragraph", function!(revise_paragraph, 6))?;
    module.define_module_function("revise_line", function!(revise_line, 7))?;
    module.define_module_function("noticed_findings", function!(noticed_findings, 2))?;
    module.define_module_function("carry_findings", function!(carry_findings, 2))?;
    module.define_module_function("material_findings", function!(material_findings, 2))?;
    module.define_module_function("wear_findings", function!(wear_findings, 2))?;
    module.define_module_function("mark_wearable", function!(mark_wearable, 3))?;
    module.define_module_function("layout_findings", function!(layout_findings, 2))?;
    module.define_module_function("lay_out_rooms", function!(lay_out_rooms, 3))?;
    module.define_module_function("lay_out_towns", function!(lay_out_towns, 4))?;
    module.define_module_function("own_box", function!(own_box, 3))?;
    module.define_module_function("footprint_findings", function!(footprint_findings, 2))?;
    module.define_module_function("place_unplaced", function!(place_unplaced, 3))?;
    module.define_module_function("footprint", function!(footprint, 2))?;
    module.define_module_function("place_in_the_world", function!(place_in_the_world, 7))?;
    module.define_module_function("start", function!(start, 3))?;
    module.define_module_function("put_off_ending", function!(put_off_ending, 2))?;
    Ok(())
}

/// `RenderedStep.submit(database, playthrough_id, line, request_token,
/// models_json) { |chunk| ... }`: one submitted line, played the way every
/// front end plays it (`Engine::submit`). Answers a JSON document, never
/// raises for anything the engine did.
fn submit(
    ruby: &Ruby,
    database: String,
    playthrough: i64,
    line: String,
    token: String,
    models: String,
) -> Result<String, RubyError> {
    let block = if ruby.block_given() {
        Some(BoxValue::new(ruby.block_proc()?))
    } else {
        None
    };
    let mut raised: Option<RubyError> = None;
    let answer = without_gvl(|| {
        let mut deliver = |chunk: &str| {
            if raised.is_some() {
                return;
            }
            if let Some(block) = &block {
                if let Err(error) = with_gvl(|| call_block(block, chunk)) {
                    raised = Some(error);
                }
            }
        };
        submitted(
            &database,
            playthrough,
            Played::Line(&line),
            &token,
            &models,
            &mut deliver,
        )
    });
    if let Some(error) = raised {
        return Err(error);
    }
    Ok(answer.to_string())
}

/// `RenderedStep.act(database, playthrough_id, request_token, unwritten,
/// models_json) { |chunk| ... }`: lets the game act in a game the player
/// narrates (`Engine::act`) -- a submission like `submit`'s, whose line is the
/// chooser's and whose act the engine picks. `unwritten` lets the pick walk
/// into a room nobody has written, which only a turn with a model may do.
/// Answers the same document `submit` does.
fn act(
    ruby: &Ruby,
    database: String,
    playthrough: i64,
    token: String,
    unwritten: bool,
    models: String,
) -> Result<String, RubyError> {
    let block = if ruby.block_given() {
        Some(BoxValue::new(ruby.block_proc()?))
    } else {
        None
    };
    let mut raised: Option<RubyError> = None;
    let answer = without_gvl(|| {
        let mut deliver = |chunk: &str| {
            if raised.is_some() {
                return;
            }
            if let Some(block) = &block {
                if let Err(error) = with_gvl(|| call_block(block, chunk)) {
                    raised = Some(error);
                }
            }
        };
        submitted(
            &database,
            playthrough,
            Played::Act { unwritten },
            &token,
            &models,
            &mut deliver,
        )
    });
    if let Some(error) = raised {
        return Err(error);
    }
    Ok(answer.to_string())
}

/// `RenderedStep.facts_card(database, playthrough_id, scene_id)`: what the
/// player writes a chosen turn's paragraph from (`Engine::facts_card`), as
/// `{"card": {...}}`, with `null` for a scene the game did not choose. Reads
/// only.
fn facts_card(database: String, playthrough: i64, scene: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.facts_card(playthrough, scene) {
            Ok(card) => json!({ "card": card.map(|card| json!({
                "scene": card.scene,
                "act": card.act,
                "found": card.found,
                "people": card.people,
                "tolls": card.tolls,
                "wounds": card.wounds,
                "ending": card.ending,
                "noticed": card.noticed,
            })) }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.write_paragraph(database, playthrough_id, scene_id, text,
/// consent)`: keeps the player's paragraph for a scene the game chose
/// (`Engine::write_paragraph_with_consent`), as `{"paragraph": id}`, beside
/// the requests a narrator would have been sent for the turn. `consent` is
/// what the paragraph may be used for (`narrates::Consent`, `none` or
/// `owner`); a word the engine does not know is refused as unsupported. A
/// second write for the same scene replaces the words and clears the audit.
fn write_paragraph(
    database: String,
    playthrough: i64,
    scene: i64,
    text: String,
    consent: String,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let Some(consent) = Consent::parse(&consent) else {
            return failed(&engine::Error::Unsupported(format!(
                "a paragraph kept for {consent:?}"
            )));
        };
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.write_paragraph_with_consent(playthrough, scene, &text, consent) {
            Ok(paragraph) => json!({ "paragraph": paragraph }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.revise_paragraph(database, playthrough_id, scene_id,
/// revision, text, consent)`: writing mode -- keeps what the owner did with a
/// model's draft of a paragraph of their own game (`Engine::revise_paragraph`),
/// as `{"paragraph": id}`. `revision` is `kept`, `edited` or `rewritten`
/// (`narrates::Revise`); `text` is ignored for `kept`, whose row copies the
/// draft. A revision or consent word the engine does not know is refused as
/// unsupported; an invited player's game as `invited`, a scene holding no
/// model's draft of this game as `no_draft`, an edit or rewrite with no words
/// as `no_words`.
fn revise_paragraph(
    database: String,
    playthrough: i64,
    scene: i64,
    revision: String,
    text: String,
    consent: String,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let (revise, consent) = match revising(&revision, &text, &consent, "a paragraph") {
            Ok(words) => words,
            Err(refused) => return refused,
        };
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.revise_paragraph(playthrough, scene, revise, consent) {
            Ok(paragraph) => json!({ "paragraph": paragraph }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.revise_line(database, playthrough_id, scene_id,
/// character_id, revision, text, consent)`: writing mode, stage 2 -- keeps
/// what the owner did with what one person said on a conversation turn of
/// their own game (`Engine::revise_line`), as `{"paragraph": id}`: the row
/// beside the scene with that person's `character_id`, apart from the
/// scene's paragraph. The words are `revise_paragraph`'s, and so are the
/// refusals; `no_draft` here is a scene where that person gave no answer a
/// model wrote in this game. The engine adds no refusal of its own for a
/// line, so `failed` has no arm for one.
fn revise_line(
    database: String,
    playthrough: i64,
    scene: i64,
    character: i64,
    revision: String,
    text: String,
    consent: String,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let (revise, consent) = match revising(&revision, &text, &consent, "a line") {
            Ok(words) => words,
            Err(refused) => return refused,
        };
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.revise_line(playthrough, scene, character, revise, consent) {
            Ok(paragraph) => json!({ "paragraph": paragraph }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// The engine's words for a revision and a consent, or the refusal of one
/// it does not know, as unsupported. `what` names the thing revised, for
/// the refusal's message.
fn revising<'a>(
    revision: &str,
    text: &'a str,
    consent: &str,
    what: &str,
) -> Result<(Revise<'a>, Consent), Value> {
    let revise = match revision {
        "kept" => Revise::Keep,
        "edited" => Revise::Edit(text),
        "rewritten" => Revise::Rewrite(text),
        other => {
            return Err(failed(&engine::Error::Unsupported(format!(
                "{what} revised as {other:?}"
            ))))
        }
    };
    let Some(consent) = Consent::parse(consent) else {
        return Err(failed(&engine::Error::Unsupported(format!(
            "{what} kept for {consent:?}"
        ))));
    };
    Ok((revise, consent))
}

/// `RenderedStep.start(database, story_id, mode)`: starts a game of a story
/// told in `mode` (`Engine::start_in`) -- the protagonist in the lowest-id
/// written room at the opening scene, this game's copies of what they carry
/// and of that room, and, in a game the player narrates, what walking into
/// that room notices -- as `{"playthrough": id}`. A mode the engine does not
/// know is refused as unsupported.
fn start(database: String, story: i64, mode: String) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let Some(mode) = Mode::parse(&mode) else {
            return failed(&engine::Error::Unsupported(format!("a game told {mode:?}")));
        };
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.start_in(story, mode) {
            Ok(playthrough) => json!({ "playthrough": playthrough }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.put_off_ending(database, playthrough_id)`: "Not yet" to
/// the ending the story offers (`Engine::put_off_ending`), so it is not
/// offered again; `/end` still ends the story on it. Writes nothing while
/// none is offered.
fn put_off_ending(database: String, playthrough: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.put_off_ending(playthrough) {
            Ok(()) => json!({ "put_off": true }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.noticed_findings(database, story_id)`: what the doctor
/// reports about the noticed records of a story's games
/// (`Engine::noticed_findings`), as `{"findings": [...]}`, each with its
/// code, severity, message, remedy and the table and id of its row. Reads
/// only.
fn noticed_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::noticed::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.carry_findings(database, story_id)`: what the doctor
/// reports about a story's arcs asking the player to hold a thing nothing
/// can pick up (`Engine::carry_findings`), in `noticed_findings`' shape.
/// Reads only.
fn carry_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::carry::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.material_findings(database, story_id)`: what the doctor
/// reports about what the things of a story are made of
/// (`Engine::material_findings`), in `noticed_findings`' shape. Reads only.
fn material_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::material::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.wear_findings(database, story_id)`: what the doctor reports
/// about the worn and wearable things of a story, in the world and in each of
/// its games (`Engine::wear_findings`), in `noticed_findings`' shape. Reads
/// only.
fn wear_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::wear::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.mark_wearable(database, story_id, dry_run)`: every thing of
/// a story, in the world and in each of its games, that names no place on a
/// body and that the kits' wear table reads as a garment by its name, given
/// that place in one transaction (`Engine::mark_wearable`), or with `dry_run`
/// only said. Each thing as its id, name and place. Asks no model.
fn mark_wearable(database: String, story: i64, dry_run: bool) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.mark_wearable(story, dry_run) {
            Ok(marked) => json!({ "items": marked.iter().map(|thing| json!({
                "id": thing.item,
                "name": thing.name,
                "wear": thing.place,
            })).collect::<Vec<_>>() }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.layout_findings(database, story_id)`: what the doctor
/// reports about the places of a story that have no layout
/// (`Engine::layout_findings`), in `noticed_findings`' shape. Reads only.
fn layout_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::reach::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.lay_out_rooms(database, story_id, dry_run)`: every room of
/// a story that stands on its own and has no layout yet, laid out in one
/// transaction (`Engine::lay_out_rooms`), or with `dry_run` only said. Each
/// room as its id, name, box and the spots its things and people were given.
/// Asks no model.
fn lay_out_rooms(database: String, story: i64, dry_run: bool) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.lay_out_rooms(story, dry_run) {
            Ok(rooms) => json!({ "rooms": rooms.iter().map(|room| json!({
                "location": room.location,
                "name": room.name,
                "box": box_json(&room.r#box),
                "items": room.items.iter().map(|(id, spot)| json!({ "id": id, "x": spot.x, "y": spot.y })).collect::<Vec<_>>(),
                "people": room.people.iter().map(|(id, spot)| json!({ "id": id, "x": spot.x, "y": spot.y })).collect::<Vec<_>>(),
            })).collect::<Vec<_>>() }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.lay_out_towns(database, story_id, dry_run, models_json)`:
/// every town of a story with no streets yet, laid out in one transaction
/// (`Engine::lay_out_towns_naming`), or with `dry_run` only said. Each town as its
/// id, name, streets, lots, and each way in and anchored building with the
/// street it now arrives on or fronts, null where no street had a doorway
/// for it; and `moved`, the rooms of a building laid out before its town's
/// plan whose box moved when it was turned to its plot's frontage. A
/// generated town is designed by one model call first (`map_creator`) when
/// `models_json` names live models; `null`, a dry run, or a document with no
/// key asks none and draws the one shape every model-free run draws.
fn lay_out_towns(
    database: String,
    story: i64,
    dry_run: bool,
    models: Option<String>,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let config: Option<Value> = match models.as_deref().map(serde_json::from_str) {
            None => None,
            Some(Ok(config)) => Some(config),
            Some(Err(_)) => return glue_error("the models document is not JSON"),
        };
        let mut live = config.filter(|_| !dry_run).map(|config| live(&config));
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        let landed = |pairs: &[(i64, Option<i64>)]| {
            pairs
                .iter()
                .map(|(location, street)| json!({ "location": location, "street": street }))
                .collect::<Vec<_>>()
        };
        let models = live.as_mut().map(|live| &mut **live as &mut dyn Models);
        match engine.lay_out_towns_naming(story, dry_run, models) {
            Ok(towns) => json!({ "towns": towns.iter().map(|town| json!({
                "location": town.location,
                "name": town.name,
                "streets": town.streets,
                "ways_in": landed(&town.ways_in),
                "anchors": landed(&town.anchors),
                "lots": town.lots,
                "moved": town.moved,
                "adopted": town.adopted,
            })).collect::<Vec<_>>() }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.footprint_findings(database, story_id)`: what the doctor
/// reports about footprints in a story's laid-out rooms
/// (`Engine::footprint_findings`): one past its room's floor, or two on the
/// same floor, in `noticed_findings`' shape. Reads only.
fn footprint_findings(database: String, story: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match diagnostic_findings(&engine, story, renderedstep_engine::footprint::findings) {
            Ok(findings) => findings_json(&findings),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.place_unplaced(database, story_id, dry_run)`: a spot, by
/// footprint, for every world thing loose on a laid-out room's floor and
/// every person in it that has none, and for each game's own copy of such a
/// thing its world row's spot, in one transaction (`Engine::place_unplaced`),
/// or with `dry_run` only said. Each room as its id, name and the spots its
/// `items`, `people` and `copies` were given. Asks no model.
fn place_unplaced(database: String, story: i64, dry_run: bool) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        let spots = |pairs: &[(i64, renderedstep_engine::boxes::Spot)]| {
            pairs
                .iter()
                .map(|(id, spot)| json!({ "id": id, "x": spot.x, "y": spot.y }))
                .collect::<Vec<_>>()
        };
        match engine.place_unplaced(story, dry_run) {
            Ok(rooms) => json!({ "rooms": rooms.iter().map(|room| json!({
                "location": room.location,
                "name": room.name,
                "items": spots(&room.items),
                "people": spots(&room.people),
                "copies": spots(&room.copies),
            })).collect::<Vec<_>>() }),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.footprint(table, row)`: the floor a row takes up, as
/// `{"width", "depth"}` in paces (`footprint::of_item`, or a person's one
/// pace by one). `row` is the row's columns as JSON. Pure.
fn footprint(table: String, row: String) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let row: Map<String, Value> = match serde_json::from_str(&row) {
            Ok(row) => row,
            Err(error) => {
                return json!({ "error": { "kind": "invalid", "message": error.to_string() } })
            }
        };
        let footprint = if table == "items" {
            renderedstep_engine::footprint::of_item(&row)
        } else {
            renderedstep_engine::footprint::PERSON
        };
        json!({ "width": footprint.width, "depth": footprint.depth })
    });
    Ok(answer.to_string())
}

/// `RenderedStep.place_in_the_world(story_id, room, table, row, standing,
/// siblings, ways)`:
/// where `Location::Placement.in_the_world` puts a row in a room, by its
/// footprint, clear of every other row the world stands there
/// (`spot::fit`), as `{"x", "y"}`, both null for a room with no box. `room`
/// and `row` are their columns as JSON, `standing` a JSON list of
/// `{"table", "row"}` for what else stands in the room, `siblings` a JSON
/// list of the columns of the rooms beside it (a window or a windowsill stands
/// against a wall none of them shares) and `ways` a JSON object of the tables
/// `footprint::kept_clear` reads -- the room and the far end of each of its
/// ways out as `locations`, and those ways as `location_connections` -- so a
/// door cell or a recorded landing is kept clear as the engine keeps it; a row
/// with no spot takes no floor. Pure; opens no database.
fn place_in_the_world(
    story: i64,
    room: String,
    table: String,
    row: String,
    standing: String,
    siblings: String,
    ways: String,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let parsed = (|| -> Result<_, String> {
            let room: Map<String, Value> =
                serde_json::from_str(&room).map_err(|e| e.to_string())?;
            let row: Map<String, Value> = serde_json::from_str(&row).map_err(|e| e.to_string())?;
            let standing: Vec<Value> =
                serde_json::from_str(&standing).map_err(|e| e.to_string())?;
            let ways: Value = serde_json::from_str(&ways).map_err(|e| e.to_string())?;
            let region = renderedstep_engine::region::Region::of(&room)?;
            let siblings: Vec<Map<String, Value>> =
                serde_json::from_str(&siblings).map_err(|e| e.to_string())?;
            let siblings = siblings
                .iter()
                .filter_map(|sibling| {
                    renderedstep_engine::region::Region::of(sibling)
                        .ok()
                        .flatten()
                })
                .collect::<Vec<_>>();
            Ok((room, row, standing, ways, region, siblings))
        })();
        let (room, row, standing, ways, region, siblings) = match parsed {
            Ok(parsed) => parsed,
            Err(message) => return json!({ "error": { "kind": "invalid", "message": message } }),
        };
        let Some(region) = region else {
            return json!({ "x": null, "y": null });
        };
        let id = row.get("id").and_then(Value::as_i64).unwrap_or_default();
        let (record, footprint) = if table == "items" {
            (
                renderedstep_engine::spot::Record::Item(id),
                renderedstep_engine::footprint::of_item(&row),
            )
        } else {
            (
                renderedstep_engine::spot::Record::Character(id),
                renderedstep_engine::footprint::PERSON,
            )
        };
        let records = renderedstep_engine::records::Records::from_json(&ways);
        let room_id = room.get("id").and_then(Value::as_i64).unwrap_or_default();
        let kept = renderedstep_engine::footprint::kept_clear(&records, story, room_id, &region);
        let taken: Vec<_> = standing
            .iter()
            .filter_map(|other| {
                let table = other.get("table")?.as_str()?;
                let row = other.get("row")?.as_object()?;
                renderedstep_engine::footprint::standing(table, row)
            })
            .collect();
        let item = (table == "items").then_some(&row);
        let at = renderedstep_engine::footprint::fit_row(
            story, &region, &siblings, record, item, footprint, &taken, &kept,
        );
        json!({ "x": at.x, "y": at.y })
    });
    Ok(answer.to_string())
}

/// `RenderedStep.own_box(story_id, room_id, kind)`: the box of a room that
/// stands on its own, at the origin of its own plane and sized from its sort
/// (`layout::own_box`). Pure; opens no database.
fn own_box(story: i64, room: i64, kind: Option<String>) -> Result<String, RubyError> {
    let answer = without_gvl(
        || json!({ "box": box_json(&renderedstep_engine::layout::own_box(story, room, kind.as_deref())) }),
    );
    Ok(answer.to_string())
}

fn box_json(r#box: &renderedstep_engine::boxes::Box) -> Value {
    json!({ "x": r#box.x, "y": r#box.y, "z": r#box.z, "width": r#box.width, "depth": r#box.depth })
}

/// Diagnostics must still read the database when gameplay refuses a malformed
/// outline. All checks retain their own rules; only the diagnostic read differs.
fn diagnostic_findings(
    engine: &Engine,
    story: i64,
    check: fn(&Records, i64) -> Vec<renderedstep_engine::noticed::Finding>,
) -> Result<Vec<renderedstep_engine::noticed::Finding>, engine::Error> {
    let records = engine.store().load_for_geometry_doctor()?;
    if records.find("stories", story).is_none() {
        return Err(engine::Error::NoSuchStory(format!("#{story}")));
    }
    Ok(check(&records, story))
}

/// Findings as `{"findings": [...]}`, each with its code, severity, message,
/// remedy and the table and id of its row.
fn findings_json(findings: &[renderedstep_engine::noticed::Finding]) -> Value {
    json!({ "findings": findings.iter().map(|finding| json!({
        "code": finding.code,
        "severity": finding.severity,
        "message": finding.message,
        "remedy": finding.remedy,
        "subject": { "table": finding.subject.0, "id": finding.subject.1 },
    })).collect::<Vec<_>>() })
}

/// What a submission plays: the line it carries, or the act the game picks.
#[derive(Clone, Copy)]
enum Played<'a> {
    Line(&'a str),
    Act { unwritten: bool },
}

/// `RenderedStep.play(database, playthrough_id, line, decision)`: one line
/// played with no model at all (`Engine::play`, or `Engine::play_deciding`
/// when `decision` stands in for the answer a person would give), in one
/// transaction. The engine sweep plays its typed steps this way.
fn play(
    database: String,
    playthrough: i64,
    line: String,
    decision: Option<String>,
) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        let played = match &decision {
            Some(decision) => engine.play_deciding(playthrough, &line, decision, &mut |_| {}),
            None => engine.play(playthrough, &line, &mut |_| {}),
        };
        match played {
            Ok(outcome) => outcome_json(&outcome),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.glance(database, playthrough_id)`: what a front end's
/// panels show between turns and which verbs are open (`Engine::glance`), as
/// one JSON document. Reads only.
fn glance(database: String, playthrough: i64) -> Result<String, RubyError> {
    let answer = without_gvl(|| {
        let engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        match engine.glance(playthrough) {
            Ok(glance) => glance_json(&glance),
            Err(error) => failed(&error),
        }
    });
    Ok(answer.to_string())
}

/// `RenderedStep.scaffold`: the narration prompt's per-turn scaffold,
/// rendered against fixed placeholders, which the prompt version digests.
fn scaffold() -> String {
    renderedstep_engine::prompt_version::scaffold()
}

/// THE SQLITE THE ENGINE CALLS IS THE SQLITE3 GEM'S. This library is also a
/// SQLite loadable extension, and this is its entry point: the name SQLite
/// derives from the file name `renderedstep_native.so`. `OneSqlite` loads
/// it into a connection of the gem's (`Database#load_extension`) once the
/// Ruby extension is required, and SQLite hands over the API table of the
/// copy that loaded it. Every SQLite call the engine makes goes through that
/// table (`rusqlite`'s `loadable_extension`), so the process holds one copy
/// of SQLite and not two. Before the table is handed over the engine can
/// call no SQLite at all: each call panics, and the panic is an error
/// document like any other.
///
/// TWO COPIES LOSE THE DATABASE'S WRITE-AHEAD LOG. POSIX file locks belong
/// to the process, so when one copy closed the database the other copy's
/// locks on it went too; another process then took the log for unused and
/// deleted it under the app's open connection (lib/one_sqlite.rb).
///
/// Registers nothing on the connection that loaded it, and refuses a SQLite
/// older than the bindings this was built with.
///
/// # Safety
///
/// Called by SQLite with the connection, the error-message slot and the API
/// table of the copy loading the extension, all valid for the call.
#[no_mangle]
pub unsafe extern "C" fn sqlite3_renderedstepnative_init(
    db: *mut rusqlite::ffi::sqlite3,
    error: *mut *mut std::ffi::c_char,
    api: *mut rusqlite::ffi::sqlite3_api_routines,
) -> std::ffi::c_int {
    rusqlite::Connection::extension_init2(db, error, api, |_| Ok(false))
}

/// THE ENGINE'S `rusqlite` IS THIS CRATE'S, or this does not compile: the
/// engine takes this crate's `Connection`. So `loadable_extension`, set on
/// `rusqlite` in Cargo.toml, is set on the engine's, and the engine cannot
/// move to another `rusqlite` and quietly compile its bundled SQLite back in.
#[allow(dead_code)]
fn engine_uses_this_rusqlite(conn: rusqlite::Connection) {
    let _ = Engine::from_connection(conn);
}

/// `RenderedStep.sqlite_version`: the version of the SQLite the engine
/// calls, or nil before one is handed over
/// (`sqlite3_renderedstepnative_init`). `OneSqlite` compares it with the
/// gem's.
fn sqlite_version() -> Option<String> {
    panic::catch_unwind(rusqlite::version)
        .ok()
        .map(str::to_string)
}

fn submitted(
    database: &str,
    playthrough: i64,
    played: Played,
    token: &str,
    models: &str,
    deliver: &mut dyn FnMut(&str),
) -> Value {
    let config: Value = match serde_json::from_str(models) {
        Ok(config) => config,
        Err(_) => return glue_error("the models document is not JSON"),
    };
    let mut engine = match Engine::open(Path::new(database)) {
        Ok(engine) => engine,
        Err(error) => return failed(&error),
    };
    let stop_after = config["stop_after"].as_str();
    match config.get("replay") {
        Some(replies) => {
            let replies = match replies.as_array().map(|replies| {
                replies
                    .iter()
                    .map(Reply::from_value)
                    .collect::<Result<Vec<_>, _>>()
            }) {
                Some(Ok(replies)) => replies,
                Some(Err(message)) => return glue_error(&message),
                None => return glue_error("replay is a list of replies"),
            };
            let mut replay = Replay::new(replies);
            // A step whose line the local reader leaves unread declares no
            // reply for it, and names the reader instead.
            if config["local_reader"].as_bool().unwrap_or(false) {
                replay = replay.with_local_classifier();
            }
            let result = play_one(
                &mut engine,
                playthrough,
                played,
                token,
                &mut replay,
                deliver,
                stop_after,
            );
            let replayed = json!({
                "calls": replay.calls(),
                "unfinished": replay.finish().err(),
            });
            answered(result, Some(replayed))
        }
        None => {
            let mut live = live(&config);
            let result = play_one(
                &mut engine,
                playthrough,
                played,
                token,
                live.as_mut(),
                deliver,
                stop_after,
            );
            answered(result, None)
        }
    }
}

/// One submission, played as `played` says.
fn play_one(
    engine: &mut Engine,
    playthrough: i64,
    played: Played,
    token: &str,
    models: &mut dyn Models,
    deliver: &mut dyn FnMut(&str),
    stop_after: Option<&str>,
) -> Result<engine::Submitted, engine::Error> {
    match played {
        Played::Line(line) => {
            engine.submit_stopping(playthrough, line, token, models, deliver, stop_after)
        }
        Played::Act { unwritten } => {
            engine.act_stopping(playthrough, token, unwritten, models, deliver, stop_after)
        }
    }
}

/// Where the live calls go, as the Ruby side read it off the environment
/// (`Playthrough::RustEngine.models`).
///
/// The classifier is always the local reader's, set up or not: with no
/// address a free-typed line is refused as the reader being down, and is
/// never handed to the model call instead.
///
/// With a `prose` route in the document (`TA_PROSE_ROUTE`), the turn's
/// streamed prose is asked of the route's model and everything else of this
/// `Live`, unchanged (`prose`).
fn live(config: &Value) -> Box<dyn Models> {
    let rest = rest_of_live(config);
    match prose::Settings::read(&config["prose"]) {
        Some(settings) => {
            let route = rest.route().clone();
            Box::new(prose::Prose::new(&settings, &route, rest))
        }
        None => Box::new(rest),
    }
}

/// Every call a turn makes, or every call but its streamed prose when the
/// prose route is on.
fn rest_of_live(config: &Value) -> Live {
    let secret = |key: &str| {
        config[key]
            .as_str()
            .map(Secret::new)
            .filter(|secret| !secret.is_blank())
    };
    let route = match (config["route"].as_str(), secret("key")) {
        (Some("direct"), Some(key)) => Route::Direct { key },
        _ => Route::None,
    };
    let system_one = match (config["system_one"].as_str(), secret("typesafe_key")) {
        (Some("typesafe"), Some(key)) => SystemOne::TypeSafe { key },
        (Some("decisions"), _) if !route.is_none() => SystemOne::Decisions,
        _ => SystemOne::Off,
    };
    let text = |key: &str| config[key].as_str().unwrap_or_default().to_string();
    let classifier = SystemOne::Local {
        endpoint: text("classifier_endpoint"),
        model: text("classifier_model"),
    };
    let live = Live::new(route)
        .with_system_one(system_one)
        .with_classifier(classifier)
        .with_kept_refusals(config["keep_refusals"].as_bool() == Some(true));
    match config["model"].as_str() {
        Some(first) => live.with_model(first),
        None => live,
    }
}

fn answered(played: Result<engine::Submitted, engine::Error>, replayed: Option<Value>) -> Value {
    let mut answer = match played {
        Ok(submitted) => json!({
            "turned": turned_json(&submitted.turned),
            "state": state_json(&submitted.state),
        }),
        Err(error) => failed(&error),
    };
    if let (Some(replayed), Some(map)) = (replayed, answer.as_object_mut()) {
        map.insert("replay".into(), replayed);
    }
    answer
}

// --- the benches -------------------------------------------------------
//
// A bench measures what the game sends, so it builds its requests with the
// engine's own builders rather than a copy of them. These entries hold the
// GVL throughout: none of them waits on anything but the block, and the
// block releases the lock itself while it waits on a provider.

/// `RenderedStep.data`: every engine data file as `{name => text}`, the
/// bytes the engine plays with. The game reads its prompt data here and
/// keeps no copy of its own (`EngineData`).
fn data() -> String {
    let files: Map<String, Value> = renderedstep_engine::data::files()
        .iter()
        .map(|(name, text)| (name.to_string(), Value::from(*text)))
        .collect();
    Value::Object(files).to_string()
}

/// `RenderedStep.request(kind, records_json, args_json)`: one request the
/// engine would send, built from a staged position's rows
/// (`EngineVectors::Records`), with nothing played and nothing written.
/// Answers the request as JSON, or an error document.
fn request(kind: String, records: String, args: String) -> String {
    let answer = panic::catch_unwind(AssertUnwindSafe(|| {
        let records = match serde_json::from_str::<Value>(&records) {
            Ok(dump) => Records::from_json(&dump),
            Err(_) => return glue_error("the records are not JSON"),
        };
        let args: Value = match serde_json::from_str(&args) {
            Ok(args) => args,
            Err(_) => return glue_error("the arguments are not JSON"),
        };
        built(&kind, &records, &args).unwrap_or_else(|message| glue_error(&message))
    }))
    .unwrap_or_else(|_| glue_error("the extension panicked"));
    answer.to_string()
}

fn built(kind: &str, records: &Records, args: &Value) -> Result<Value, String> {
    let int = |key: &str| {
        args[key]
            .as_i64()
            .ok_or_else(|| format!("{kind} needs an integer {key}"))
    };
    let text = |key: &str| args[key].as_str();
    let game = || int("playthrough").map(|id| Game::new(records, id));
    let row = |table: &str, key: &str| -> Result<&renderedstep_engine::records::Row, String> {
        let id = int(key)?;
        records
            .find(table, id)
            .ok_or_else(|| format!("there is no {table} {id}"))
    };
    Ok(match kind {
        "narration" => {
            let handled = handled_of(&args["handled"])?;
            narration::call(
                game()?,
                text("command").unwrap_or_default(),
                text("fact"),
                text("doing"),
                handled,
            )
            .to_request()
        }
        // The ask on a turn the player put something on, took it off,
        // picked it up or put it down, told in the game's own line `act`:
        // only what else the game recorded. Null where nothing else was,
        // which asks no narrator.
        "reaction" => {
            let handled = handled_of(&args["handled"])?;
            match narration::reaction_call(game()?, text("act").unwrap_or_default(), handled) {
                Some(call) => call.to_request(),
                None => Value::Null,
            }
        }
        // The game's own line for a thing put on (`wear`) or taken off
        // (`remove`), as the turn says it of a thing already in hand.
        "own_act_words" => {
            let item = row("items", "item")?;
            Value::from(match text("act") {
                Some("wear") => renderedstep_engine::turn::put_on(item, false),
                Some("remove") => renderedstep_engine::turn::took_off(item),
                _ => return Err("an act is wear or remove".into()),
            })
        }
        "ending" => {
            let outcome = row("quest_outcomes", "outcome")?;
            narration::ending_call(game()?, outcome).to_request()
        }
        "narration_context" => {
            let handled = handled_of(&args["handled"])?;
            let ending = match args["ending"].as_i64() {
                Some(outcome) => Some(
                    records
                        .find("quest_outcomes", outcome)
                        .ok_or_else(|| format!("there is no quest_outcomes {outcome}"))?,
                ),
                None => None,
            };
            let moment = Moment {
                game: game()?,
                handled,
                ending,
            };
            Value::from(moment.narration_context(
                args["plan"].as_bool().unwrap_or(true),
                args["arc"].as_bool().unwrap_or(true),
            ))
        }
        "character_context" => {
            let character = row("characters", "character")?;
            let moment = Moment::new(game()?);
            let replayed = args["replayed"]
                .as_i64()
                .unwrap_or(dialogue::HISTORY_EXCHANGES);
            json!({
                "context": moment.character_context(character, replayed, text("query")),
                "personal_facts": moment.personal_facts(character),
            })
        }
        "memory" => {
            let game = game()?;
            let character = row("characters", "character")?;
            let replayed = args["replayed"]
                .as_i64()
                .unwrap_or(dialogue::HISTORY_EXCHANGES);
            let query = text("query");
            let recall: Vec<Value> = memory::recall(&game, character, query, replayed, memory::CONCLUSIONS)
                .into_iter()
                .map(|found| json!({ "id": renderedstep_engine::records::id(found), "resolution": memory::resolution(found) }))
                .collect();
            let recollection = match args["interaction"].as_i64() {
                Some(interaction) => {
                    let found = records
                        .find("interactions", interaction)
                        .ok_or_else(|| format!("there is no interactions {interaction}"))?;
                    Value::from(memory::recollection(&game, found))
                }
                None => Value::Null,
            };
            json!({
                "recall": recall,
                "recollection": recollection,
                "conclusions": renderedstep_engine::moment::conclusions(&game, character, replayed, query),
                "recollections": renderedstep_engine::moment::recollections(&game, character, replayed, query),
            })
        }
        "framing" => Value::from(renderedstep_engine::facts::framing(
            text("context").unwrap_or_default(),
            text("command").unwrap_or_default(),
            text("fact"),
            text("doing"),
        )),
        "handled_note" => Value::from(match text("direction") {
            Some("taken") => Direction::Taken.note(),
            Some("dropped") => Direction::Dropped.note(),
            Some("worn") => Direction::Worn.note(),
            Some("removed") => Direction::Removed.note(),
            _ => return Err("a direction is taken, dropped, worn or removed".into()),
        }),
        "character" => {
            let game = game()?;
            let character = row("characters", "character")?;
            dialogue::character_request_offering(
                &game,
                character,
                text("line").unwrap_or_default(),
                args["offered_item"].as_i64(),
            )
        }
        "interaction_narration" => {
            let game = game()?;
            let character = row("characters", "character")?;
            let reaction = args["reaction"].as_object().cloned().unwrap_or_default();
            dialogue::narrator_request(
                &game,
                character,
                text("line").unwrap_or_default(),
                &reaction,
                text("fact").unwrap_or_default(),
            )
        }
        "classifier" => {
            let room = room_of(records, int("playthrough")?);
            let call = classifier::call(records, &room, text("line").unwrap_or_default());
            let mut request = call.to_request();
            request["temperature"] = call.temperature.clone().unwrap_or(Value::Null);
            request
        }
        "cascade" => {
            let room = room_of(records, int("playthrough")?);
            let state = cascade::State::new(&room, text("line").unwrap_or_default());
            json!({ "state": state.to_json(), "questions": cascade::request(&state) })
        }
        "volition" => {
            let game = game()?;
            let characters = args["characters"]
                .as_array()
                .ok_or("volition needs its characters")?
                .iter()
                .map(|who| {
                    who.as_i64()
                        .map(|id| game.character(id))
                        .ok_or("a character is an id")
                })
                .collect::<Result<Vec<_>, _>>()?;
            let speakers: Vec<i64> = args["speakers"]
                .as_array()
                .map(|speakers| speakers.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            let location = row("locations", "location")?;
            volition::request_asking(&game, &characters, &speakers, location, text("line"))
        }
        "speech_choices" => {
            let game = game()?;
            let character = row("characters", "character")?;
            let location = row("locations", "location")?;
            Value::Array(
                volition::speech_choices(&game, character, location)
                    .into_iter()
                    .map(|(token, fact)| json!({ "token": token, "fact": fact }))
                    .collect(),
            )
        }
        // The shout somebody in `location` has on offer with the player in
        // `party`, `{token, fact}`, or null where none is: what a bench
        // staging the row writes, in the engine's own words.
        "shout_choice" => {
            let game = game()?;
            let character = row("characters", "character")?;
            let location = row("locations", "location")?;
            let party = int("party")?;
            match volition::shout_choice(&game, character, location, party) {
                Some((token, fact)) => json!({ "token": token, "fact": fact }),
                None => Value::Null,
            }
        }
        "arrival" => {
            let location = row("locations", "location")?;
            let game = args["playthrough"]
                .as_i64()
                .map(|id| Game::new(records, id));
            let previous_scene = match args["previous_scene"].as_i64() {
                Some(scene) => Some(
                    records
                        .find("scenes", scene)
                        .ok_or_else(|| format!("there is no scene {scene}"))?,
                ),
                None => None,
            };
            // The rows the people there wrote as the party came in, which the
            // arrival tells: none unless a caller names them.
            let reactions: Vec<i64> = args["reactions"]
                .as_array()
                .map(|rows| rows.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            // The rows the others wrote on the same turn, before the arrival
            // is asked for; it tells whoever of them walked in after the
            // party, and nothing else: none unless a caller names them.
            let settled: Vec<i64> = args["settled"]
                .as_array()
                .map(|rows| rows.iter().filter_map(Value::as_i64).collect())
                .unwrap_or_default();
            // What has changed since the game last left the room, as a move
            // into it finds it before anybody there reacts; none where the
            // game kept no record of leaving it.
            let since = game
                .as_ref()
                .and_then(|game| revisit::since(game, location));
            Arrival {
                records,
                location,
                previous_scene,
                game,
                opening: args["opening"].as_bool().unwrap_or(false),
                reactions: &reactions,
                since: since.as_ref(),
            }
            .request_after(&settled)
        }
        // New-game initialization only. The Rails creation callback asks the
        // engine for its recorded state after taking the opening snapshots.
        // Existing games, restores and database copies never call this.
        "perception_initial" => {
            let story = records.find("stories", int("story")?).ok_or("no story")?;
            match renderedstep_engine::perception::state::State::for_new_game(
                records,
                story,
                args["location"].as_i64(),
            )? {
                Some(mut state) => {
                    if let (Some(game), Some(room)) = (
                        args["playthrough"]
                            .as_i64()
                            .map(|id| Game::new(records, id)),
                        args["location"]
                            .as_i64()
                            .and_then(|id| records.find("locations", id)),
                    ) {
                        renderedstep_engine::perception::view::View::compute(&game, &state, room)
                            .remember(&mut state);
                    }
                    json!({"profile": renderedstep_engine::perception::PROFILE, "state": state})
                }
                None => Value::Null,
            }
        }
        "perception_portals" => serde_json::to_value(renderedstep_engine::perception::portals(
            records,
            row("locations", "location")?,
        ))
        .map_err(|e| e.to_string())?,
        "perception_findings" => findings_json(&renderedstep_engine::perception::findings(
            records,
            int("story")?,
        )),
        // Pure geometry readers: no database, random layout or provider call.
        "floor_geometry" => floor_geometry(args)?,
        "floor_findings" => findings_json(&renderedstep_engine::region::findings(
            records,
            int("story")?,
        )),
        "floor_plan" => {
            let location = row("locations", "location")?;
            match renderedstep_engine::plan::Plan::of(records, location) {
                Some(plan) => {
                    json!({"sentences":plan.sentences(), "narrator_sentences":plan.narrator_sentences(), "plan":plan.to_json()})
                }
                None => Value::Null,
            }
        }
        "room" => room_json(&room_of(records, int("playthrough")?)),
        other => return Err(format!("no request builder called {other}")),
    })
}

/// The engine's exact occupied geometry, projected as JSON for Ruby's value
/// object, validators and renderer. Invalid input is diagnostic data, never
/// an enclosing-rectangle fallback.
fn floor_geometry(args: &Value) -> Result<Value, String> {
    use renderedstep_engine::{boxes::Spot, region::Region};
    let region = |value: &Value| -> Result<Region, String> {
        let row = value.as_object().ok_or("a floor needs a room record")?;
        Region::of(row)?.ok_or_else(|| "a floor needs complete room bounds".into())
    };
    let here = match region(&args["room"]) {
        Ok(region) => region,
        Err(why) => return Ok(json!({"invalid":why})),
    };
    let bounds = here.bounds();
    let vertices = here.shape().map(|s| s.vertices.clone()).unwrap_or_else(|| {
        vec![
            [0, 0],
            [bounds.width, 0],
            [bounds.width, bounds.depth],
            [0, bounds.depth],
        ]
    });
    let anchor = here.anchor();
    let mut result = json!({
        "area":here.area(), "anchor":[anchor.x,anchor.y],
        "bands":here.bands().iter().map(box_json).collect::<Vec<_>>(),
        "outline":vertices.iter().map(|[x,y]| [x+bounds.x,y+bounds.y]).collect::<Vec<_>>(),
        "label":here.shape_words().map(|(_,label)|label),
        "clearance":here.has_clearance(renderedstep_engine::interior::MINIMUM_SIDE)
    });
    if let Some(seed) = args["seed"].as_str() {
        let seed = seed.parse::<i128>().map_err(|e| e.to_string())?;
        let spot = here.sample(&mut renderedstep_engine::random::Random::new(seed));
        result["sample"] = json!([spot.x, spot.y]);
    }
    if let (Some(x), Some(y)) = (args["point"]["x"].as_i64(), args["point"]["y"].as_i64()) {
        result["contains"] = json!(here.contains(Spot { x, y }));
        let spot = here.clamp(Spot { x, y });
        result["clamped"] = json!([spot.x, spot.y]);
    }
    if !args["other"].is_null() {
        let there = match region(&args["other"]) {
            Ok(region) => region,
            Err(why) => return Ok(json!({"invalid":why})),
        };
        result["overlaps"] = json!(here.overlaps(&there));
        result["shared_ground"] = json!(here
            .shared_ground(&there)
            .iter()
            .map(box_json)
            .collect::<Vec<_>>());
        result["overlap_anchors"] = json!(here
            .landing_anchors(&there)
            .iter()
            .map(|p| [p.x, p.y])
            .collect::<Vec<_>>());
        result["door"] = here
            .door(&there)
            .map(|wall| {
                let [from, to] = wall.endpoints();
                json!({"from":from,"to":to,"outward":wall.outward})
            })
            .unwrap_or(Value::Null);
    }
    Ok(result)
}

/// The item a turn moved and which way, as `{item, direction}`, or none.
fn handled_of(handled: &Value) -> Result<Option<Handled>, String> {
    match (handled["item"].as_i64(), handled["direction"].as_str()) {
        (Some(item), Some("taken")) => Ok(Some(Handled {
            item,
            direction: Direction::Taken,
        })),
        (Some(item), Some("dropped")) => Ok(Some(Handled {
            item,
            direction: Direction::Dropped,
        })),
        (Some(item), Some("worn")) => Ok(Some(Handled {
            item,
            direction: Direction::Worn,
        })),
        (Some(item), Some("removed")) => Ok(Some(Handled {
            item,
            direction: Direction::Removed,
        })),
        (None, None) => Ok(None),
        _ => Err("handled is an item and taken, dropped, worn or removed".into()),
    }
}

/// A room's closed sets, by name, the way a caller offers them to a model.
fn room_json(room: &Room) -> Value {
    json!({
        "exits": room.exits.iter().map(|exit| exit.place.name.clone()).collect::<Vec<_>>(),
        "cast": room.cast.iter().map(|person| json!({ "fullname": person.fullname, "nickname": person.nickname })).collect::<Vec<_>>(),
        "lying": room.lying.iter().map(|thing| thing.name.clone()).collect::<Vec<_>>(),
        "carried": room.carried.iter().map(|thing| thing.name.clone()).collect::<Vec<_>>(),
        "physical": room.physical_actions().iter().map(|choice| json!({
            "token": choice.token(),
            "name": choice.name(),
            "kind": choice.kind,
            "binding": [
                choice.item.as_ref().map(|thing| thing.name.clone()),
                choice.recipient.as_ref().map(|person| person.fullname.clone()),
                choice.connection.as_ref().map(|exit| json!([room.here.as_ref().map(|here| here.name.clone()), exit.place.name])),
                choice.tool.as_ref().map(|thing| thing.name.clone()),
            ],
        })).collect::<Vec<_>>(),
    })
}

/// `RenderedStep.read_line(records_json, playthrough_id, line, system_one,
/// local) { |call| ... }`: the line read the way a turn reads it
/// (`classifier::read`), over a staged position's rows, with each call the
/// reading makes handed to the block (see [`Hosted`]). With `local` the
/// block is the local reader, and the line is read as play reads it once the
/// server names one (`classifier::read_locally`). Writes nothing.
fn read_line(
    ruby: &Ruby,
    records: String,
    playthrough: i64,
    line: String,
    system_one: bool,
    local: bool,
) -> Result<String, RubyError> {
    let block = ruby.block_proc()?;
    let mut host = Hosted::new(block, system_one);
    host.local = local;
    let answer = panic::catch_unwind(AssertUnwindSafe(|| {
        let records = match serde_json::from_str::<Value>(&records) {
            Ok(dump) => Records::from_json(&dump),
            Err(_) => return glue_error("the records are not JSON"),
        };
        let room = room_of(&records, playthrough);
        let call = classifier::call(&records, &room, &line);
        match classifier::read(&room, &call, &line, &mut host) {
            Ok(reading) => json!({
                "intent": intent_json(&reading.intent),
                "resolved_by": reading.path,
                "target_present": reading.target_present,
                "named_more_than_one": reading.named_more_than_one,
            }),
            Err(failure) => json!({ "error": { "kind": "model", "failure": failure_kind(&failure), "message": failure.to_string() } }),
        }
    }))
    .unwrap_or_else(|_| glue_error("the extension panicked"));
    host.finish(answer)
}

/// What a line was read as, with the name each record answers to.
fn intent_json(intent: &Intent) -> Value {
    let label = |record: Option<Record>| record.map(|record| record.label());
    let target = match &intent.physical {
        Some(choice) => Some(choice.name()),
        None => label(intent.subject()),
    };
    json!({
        "action": intent.action,
        "target": target,
        "token": intent.physical.as_ref().map(|choice| choice.token()),
        "also_named": label(intent.also_named.clone()),
        "thrown_at": label(intent.at.clone()),
        "unknown_action": intent.unknown_action,
        "refused": intent.refused(),
        "reached_for_nothing": intent.reached_for_nothing(),
        "named_more_than_one": intent.named_more_than_one(),
    })
}

/// `RenderedStep.submit_fixed(database, playthrough_id, line, token,
/// fixed_json, system_one) { |call| ... }`: one submitted line played on a
/// committed database the way every front end plays it, read as
/// `fixed_json` (`{action, target}`) says wherever the classifier would
/// have been asked (`Engine::submit_fixed`), with every other call handed to
/// the block. Answers what `submit` answers, plus `calls`: every request
/// the turn made, in order.
fn submit_fixed(
    ruby: &Ruby,
    database: String,
    playthrough: i64,
    line: String,
    token: String,
    fixed: String,
    system_one: bool,
) -> Result<String, RubyError> {
    let block = ruby.block_proc()?;
    let mut host = Hosted::new(block, system_one);
    let answer = panic::catch_unwind(AssertUnwindSafe(|| {
        let fixed: Value = match serde_json::from_str(&fixed) {
            Ok(fixed) => fixed,
            Err(_) => return glue_error("the fixed reading is not JSON"),
        };
        let Some(action) = fixed["action"].as_str() else {
            return glue_error("a fixed reading names its action");
        };
        let fixed = Fixed {
            action: action.to_string(),
            target: fixed["target"].as_str().map(str::to_string),
        };
        let mut engine = match Engine::open(Path::new(&database)) {
            Ok(engine) => engine,
            Err(error) => return failed(&error),
        };
        let played =
            engine.submit_fixed(playthrough, &line, &token, &fixed, &mut host, &mut |_| {});
        answered(played, None)
    }))
    .unwrap_or_else(|_| glue_error("the extension panicked"));
    host.finish(answer)
}

/// The models a bench turn asks: each call handed to a Ruby block as one
/// JSON document, and its answer read back from the JSON the block returns.
///
/// A chat call is `{kind: "chat", purpose, system, user, schema, history,
/// temperature, stream}`, answered with `{content, model}` or with
/// `{failure: {kind, message}}`; a System One call is `{kind: "system_one",
/// purpose, state, questions}`, answered with the provider's body or with
/// `{unavailable: message}`. Nothing is written here: the block keeps
/// whatever receipts it keeps. An exception the block raises is kept, the
/// call it answered fails, and it is raised again once the engine returns.
struct Hosted {
    block: Proc,
    system_one: bool,
    /// Whether the block is the local reader ([`classifier::Reader::local`]).
    local: bool,
    calls: Vec<Value>,
    raised: Option<RubyError>,
}

impl Hosted {
    fn new(block: Proc, system_one: bool) -> Hosted {
        Hosted {
            block,
            system_one,
            local: false,
            calls: Vec::new(),
            raised: None,
        }
    }

    /// Hands `request` to the block and parses what it returns.
    fn hand(&mut self, request: Value) -> Result<Value, String> {
        self.calls.push(request.clone());
        if self.raised.is_some() {
            return Err("an earlier call raised".into());
        }
        let ruby = unsafe { Ruby::get_unchecked() };
        let returned = self
            .block
            .call::<_, magnus::Value>((ruby.str_new(&request.to_string()),))
            .and_then(String::try_convert);
        match returned {
            Ok(text) => {
                serde_json::from_str(&text).map_err(|_| "the block did not answer JSON".to_string())
            }
            Err(error) => {
                self.raised = Some(error);
                Err("the block raised".into())
            }
        }
    }

    /// The answer document with the calls made, or the block's exception.
    fn finish(self, mut answer: Value) -> Result<String, RubyError> {
        if let Some(error) = self.raised {
            return Err(error);
        }
        if let Some(fields) = answer.as_object_mut() {
            fields.insert("calls".into(), Value::Array(self.calls));
        }
        Ok(answer.to_string())
    }
}

fn failure_of(document: &Value) -> Failure {
    let message = document["message"].as_str().unwrap_or_default().to_string();
    match document["kind"].as_str() {
        Some("no_model") => Failure::NoModel,
        Some("unauthorized") => Failure::Unauthorized(message),
        Some("crisis") => Failure::Crisis(message),
        Some("refused") => Failure::Refused(message),
        Some("schema_ignored") => Failure::SchemaIgnored(message),
        Some("rejected") => Failure::Rejected(message),
        Some("unavailable") => Failure::Unavailable(message),
        Some("provider") => Failure::Provider(message),
        _ => Failure::Unexpected(message),
    }
}

impl Hosted {
    fn chat(&mut self, purpose: &str, call: &Call, stream: bool) -> Result<Answer, Failure> {
        let mut request = call.to_request();
        request["kind"] = Value::from("chat");
        request["purpose"] = Value::from(purpose);
        request["temperature"] = call.temperature.clone().unwrap_or(Value::Null);
        request["stream"] = Value::from(stream);
        let answered = self.hand(request).map_err(Failure::Unexpected)?;
        if let Some(failure) = answered.get("failure") {
            return Err(failure_of(failure));
        }
        Ok(Answer {
            content: answered["content"].clone(),
            model: answered["model"].as_str().map(str::to_string),
        })
    }
}

impl Models for Hosted {
    fn ask(
        &mut self,
        _book: &mut Book,
        agent: &mut Agent,
        call: &Call,
        verify: Option<Verify>,
        on_chunk: Option<&mut (dyn FnMut(&str) + '_)>,
    ) -> Result<Answer, Failure> {
        let answer = self.chat(agent.purpose(), call, on_chunk.is_some())?;
        if let Some(verify) = verify {
            verify(&answer.content).map_err(Failure::Rejected)?;
        }
        if let Some(on_chunk) = on_chunk {
            on_chunk(answer.text());
        }
        Ok(answer)
    }

    fn system_one(&self) -> bool {
        self.system_one
    }

    fn ask_questions(
        &mut self,
        _book: &mut Book,
        filed: &Filed,
        state: &Value,
        questions: &Value,
    ) -> Result<Value, Unavailable> {
        let request = json!({ "kind": "system_one", "purpose": filed.purpose, "state": state, "questions": questions });
        let answered = self.hand(request).map_err(Unavailable)?;
        match answered.get("unavailable") {
            Some(reason) => Err(Unavailable(
                reason.as_str().unwrap_or("unavailable").to_string(),
            )),
            None => Ok(answered),
        }
    }
}

impl classifier::Reader for Hosted {
    fn system_one(&self) -> bool {
        self.system_one
    }

    fn local(&self) -> bool {
        self.local
    }

    fn questions(&mut self, state: &Value, questions: &Value) -> Result<Value, Unavailable> {
        let request = json!({ "kind": "system_one", "purpose": "classifier", "state": state, "questions": questions });
        let answered = self.hand(request).map_err(Unavailable)?;
        match answered.get("unavailable") {
            Some(reason) => Err(Unavailable(
                reason.as_str().unwrap_or("unavailable").to_string(),
            )),
            None => Ok(answered),
        }
    }

    fn classifier(&mut self, call: &Call) -> Result<Answer, Failure> {
        self.chat("classifier", call, false)
    }
}

// --- Ruby, carefully -----------------------------------------------------

fn call_block(block: &BoxValue<Proc>, chunk: &str) -> Result<(), RubyError> {
    let ruby = unsafe { Ruby::get_unchecked() };
    block
        .call::<_, magnus::Value>((ruby.str_new(chunk),))
        .map(|_| ())
}

/// Runs `work` with the GVL released, and answers what it answered; a panic
/// in it becomes an error document here rather than unwinding into C.
fn without_gvl<W: FnOnce() -> Value>(work: W) -> Value {
    struct Call<F> {
        work: Option<F>,
        answer: Option<Value>,
    }
    unsafe extern "C" fn run<F: FnOnce() -> Value>(data: *mut c_void) -> *mut c_void {
        let call = unsafe { &mut *(data as *mut Call<F>) };
        let work = call.work.take();
        call.answer = Some(
            panic::catch_unwind(AssertUnwindSafe(|| work.map_or(Value::Null, |work| work())))
                .unwrap_or_else(|_| glue_error("the extension panicked")),
        );
        ptr::null_mut()
    }
    let mut call = Call {
        work: Some(work),
        answer: None,
    };
    unsafe {
        rb_sys::rb_thread_call_without_gvl(
            Some(run::<W>),
            &mut call as *mut Call<W> as *mut c_void,
            None,
            ptr::null_mut(),
        );
    }
    call.answer
        .unwrap_or_else(|| glue_error("the engine did not answer"))
}

/// Runs `work` holding the GVL again, from inside [`without_gvl`].
fn with_gvl<T, W: FnOnce() -> Result<T, RubyError>>(work: W) -> Result<T, RubyError> {
    struct Call<F, T> {
        work: Option<F>,
        answer: Option<Result<T, RubyError>>,
        panicked: bool,
    }
    unsafe extern "C" fn run<F: FnOnce() -> Result<T, RubyError>, T>(
        data: *mut c_void,
    ) -> *mut c_void {
        let call = unsafe { &mut *(data as *mut Call<F, T>) };
        if let Some(work) = call.work.take() {
            match panic::catch_unwind(AssertUnwindSafe(work)) {
                Ok(answer) => call.answer = Some(answer),
                Err(_) => call.panicked = true,
            }
        }
        ptr::null_mut()
    }
    let mut call = Call {
        work: Some(work),
        answer: None,
        panicked: false,
    };
    unsafe {
        rb_sys::rb_thread_call_with_gvl(
            Some(run::<W, T>),
            &mut call as *mut Call<W, T> as *mut c_void,
        );
    }
    if call.panicked {
        panic!("delivering prose panicked");
    }
    call.answer.expect("the block was called")
}

// --- the documents -------------------------------------------------------

/// An engine error as the Ruby side sorts it: `kind` names the variant, and
/// `failure` the kind of model failure for `model`.
fn failed(error: &engine::Error) -> Value {
    use engine::Error::*;
    let (kind, failure) = match error {
        SchemaMismatch { .. } => ("schema_mismatch", None),
        SchemaChanged { .. } => ("schema_changed", None),
        NoSuchPlaythrough(_) => ("no_such_playthrough", None),
        NoSuchStory(_) => ("no_such_story", None),
        Database(_) => ("database", None),
        Unsupported(_) => ("unsupported", None),
        Panicked(_) => ("panicked", None),
        Model(failure) => ("model", Some(failure_kind(failure))),
        Interrupted => ("interrupted", None),
        PreviouslyFailed => ("previously_failed", None),
        Stopped(_) => ("stopped", None),
        WrongMode { .. } => ("wrong_mode", None),
        NotChosen { .. } => ("not_chosen", None),
        Invited { .. } => ("invited", None),
        NoDraft { .. } => ("no_draft", None),
        NoWords { .. } => ("no_words", None),
    };
    json!({ "error": { "kind": kind, "failure": failure, "message": error.to_string() } })
}

fn failure_kind(failure: &Failure) -> &'static str {
    match failure {
        Failure::NoModel => "no_model",
        Failure::Unauthorized(_) => "unauthorized",
        Failure::Crisis(_) => "crisis",
        Failure::Refused(_) => "refused",
        Failure::SchemaIgnored(_) => "schema_ignored",
        Failure::Rejected(_) => "rejected",
        Failure::Provider(_) => "provider",
        Failure::Unavailable(_) => "unavailable",
        Failure::Unexpected(_) => "unexpected",
    }
}

/// A failure of this file rather than of the engine; the Ruby side plays
/// the line itself, as it does for a panic.
fn glue_error(message: &str) -> Value {
    json!({ "error": { "kind": "panicked", "failure": null, "message": message } })
}

fn turned_json(turned: &Turned) -> Value {
    json!({
        "scene": turned.scene,
        "refusal": turned.refusal.as_ref().map(|refusal| json!({
            "kind": refusal.kind,
            "typed": refusal.typed,
            "fact": refusal.fact,
            "offer": refusal.offer,
            "text": refusal.text(),
        })),
        "safety_notice": turned.safety_notice,
        "setup": turned.setup,
    })
}

fn outcome_json(outcome: &Outcome) -> Value {
    json!({ "report": report_json(&outcome.report), "state": state_json(&outcome.state) })
}

fn report_json(report: &Report) -> Value {
    json!({
        "understood": report.understood,
        "change": report.change,
        "refusal": report.refusal,
        "note": report.note,
        "resolved_by": report.resolved_by,
    })
}

fn thing_json(thing: &glanced::Thing) -> Value {
    json!({ "id": thing.id, "name": thing.name, "on": thing.on, "noticed_at": thing.noticed_at })
}

fn glance_json(glance: &Glance) -> Value {
    let target = |target: &glanced::Target| match &target.token {
        Some(token) => json!({
            "name": target.name, "token": token, "kind": target.kind, "line": target.line,
        }),
        // A look around the room (`examine` in a game the player narrates)
        // is no record and no attempt: its kind and its line, by name.
        None if target.kind.is_some() => json!({
            "id": target.id, "name": target.name, "kind": target.kind, "line": target.line,
        }),
        None => json!({ "id": target.id, "name": target.name }),
    };
    json!({
        "room": glance.here.as_ref().map(|here| json!({
            "id": here.id, "name": here.name, "within": here.within, "safe": here.safe,
        })),
        "exits": glance.exits.iter()
            .map(|exit| json!({ "id": exit.id, "name": exit.name, "written": exit.written, "open": exit.open }))
            .collect::<Vec<_>>(),
        "people": glance.people.iter()
            .map(|person| json!({
                "id": person.id, "name": person.name, "condition": person.condition,
                "foe": person.foe, "provoked": person.provoked,
            }))
            .collect::<Vec<_>>(),
        "fixtures": glance.fixtures.iter()
            .map(|fixture| json!({
                "id": fixture.id, "name": fixture.name, "holds": fixture.holds,
                "state": fixture.state, "searched": fixture.searched, "on": fixture.on,
                "noticed_at": fixture.noticed_at,
            }))
            .collect::<Vec<_>>(),
        "lying_here": glance.lying_here.iter().map(thing_json).collect::<Vec<_>>(),
        "counts": json!({
            "visible": glance.counts.visible, "unsearched": glance.counts.unsearched,
            "unnoticed": glance.counts.unnoticed,
        }),
        "carrying": glance.carrying.iter().map(thing_json).collect::<Vec<_>>(),
        "condition": glance.condition,
        "sheet": glance.sheet,
        "next_beat": glance.next_beat,
        "story_time": glance.story_time,
        "floor": glance.floor.as_ref().map(|floor| json!({
            "name": floor.name, "falls_at": floor.falls_at,
            "minutes_left": floor.minutes_left, "countdown": floor.countdown,
        })),
        "collapse": glance.collapse,
        "ending_due": glance.ending_due,
        "ending_offer": glance.ending_offer.as_ref().map(|offer| json!({
            "heading": offer.heading, "goals": offer.goals, "question": offer.question,
            "end": offer.end, "end_line": offer.end_line, "not_yet": offer.not_yet,
        })),
        "over": glance.over,
        "ended": glance.ended,
        "verbs": glance.verbs.iter()
            .map(|verb| json!({
                "name": verb.name,
                "available": verb.available(),
                "reason": verb.reason,
                "targets": verb.targets.iter().map(target).collect::<Vec<_>>(),
                "aims": verb.aims.as_ref().map(|aims| aims.iter().map(target).collect::<Vec<_>>()),
                "word": verb.word,
            }))
            .collect::<Vec<_>>(),
        "slash_menu": {
            "verbs": glance.slash_menu.verbs.iter()
                .map(|verb| json!({ "word": verb.word, "hint": verb.hint }))
                .collect::<Vec<_>>(),
            "targets": Value::Object(glance.slash_menu.targets.iter()
                .map(|(word, names)| (word.clone(), json!(names)))
                .collect::<Map<_, _>>()),
        },
        "state": state_json(&glance.state),
        "mode": glance.mode.as_str(),
        "waiting": glance.waiting,
    })
}

fn state_json(state: &State) -> Value {
    let room = |room: &renderedstep_engine::outcome::Room| json!({ "id": room.id, "name": room.name, "detail": room.detail, "storey": room.storey });
    let named = |rows: &[renderedstep_engine::outcome::Named]| -> Value {
        rows.iter()
            .map(|row| json!({ "id": row.id, "name": row.name }))
            .collect()
    };
    let pairs = |pairs: Vec<(String, Value)>| -> Value {
        Value::Object(pairs.into_iter().collect::<Map<_, _>>())
    };
    json!({
        "location": state.location.as_ref().map(room),
        "exits": state.exits.iter().map(room).collect::<Vec<_>>(),
        "here": named(&state.here),
        "carrying": named(&state.carrying),
        "present": named(&state.present),
        "foes": named(&state.foes),
        "inscription": state.inscription.iter()
            .map(|row| json!({ "id": row.id, "name": row.name, "text": row.text }))
            .collect::<Vec<_>>(),
        "hp": state.hp,
        "hp_of": pairs(state.hp_of.iter().map(|(name, hp)| (name.clone(), json!(hp))).collect()),
        "abilities": state.abilities.as_ref().map(|abilities| {
            pairs(abilities.iter().map(|(name, score)| (name.clone(), json!(score))).collect())
        }),
        "dead": state.dead,
        "quest": pairs(state.quest.iter().map(|(position, beat)| (position.to_string(), json!(beat))).collect()),
        "ending": state.ending,
        "ending_words": state.ending_words,
        "scheduled": state.scheduled,
        "fired": state.fired,
    })
}
