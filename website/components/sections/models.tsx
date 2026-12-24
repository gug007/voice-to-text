import Link from "next/link";
import type { CSSProperties } from "react";

import { CloudModelList } from "@/components/cloud-model-list";
import {
  CLOUD_PROVIDERS_OR,
  cloudModels,
  defaultModel,
  formatDownloadSize,
  formatPrice,
  formatQuality,
  joinNames,
  liveOnStopModelNames,
  liveTextModelNames,
  localModels,
  MODEL_CATALOG,
  type ModelFact,
  WHISPER_OFFLINE_NOTE,
} from "@/lib/app-facts";
import { countWord } from "@/lib/seo";

import s from "./models.module.css";

type MeterVars = CSSProperties & Record<"--q", string>;
type RankVars = CSSProperties & Record<"--rank", number>;

/** Cloud models a phone lists before "Show all"; the rest are a tap away. */
const PHONE_CLOUD_VISIBLE = 6;

const CLOUD_NOTE_DEFAULT = "Dictation, conversations and files";

/** Best score first; at equal scores a measured one beats an "≈" one, then catalog order. */
function byScore(a: ModelFact, b: ModelFact): number {
  return b.quality - a.quality || Number(a.qualityApprox) - Number(b.qualityApprox);
}

/** "25 European languages" as the number and what it counts. */
function splitLanguages(model: ModelFact): [count: string, noun: string] {
  const [count, ...noun] = model.languagesInApp.split(" ");
  return [count, noun.join(" ")];
}

/** One plain line on what a cloud model does differently, straight from the catalog flags. */
function cloudNote(model: ModelFact): string {
  if (model.diarize) return "Labels who said what — for conversations and files";
  if (model.live && model.liveTextCadence === "word by word") return "With the Large HUD, text appears word by word as you speak — dictation only";
  if (model.live && model.liveTextCadence === "phrase by phrase") return "With the Large HUD, text appears phrase by phrase, after each short pause — dictation only";
  if (model.live) return "Streams while you speak; the text appears only when you stop — dictation only";
  return CLOUD_NOTE_DEFAULT;
}

/** The score as a screen reader should say it: "≈" is often skipped, "about" is not. */
function spokenQuality(model: ModelFact): string {
  return `${model.qualityApprox ? "about " : ""}${model.quality.toFixed(1)}`;
}

/** The model a fresh install uses, with the three numbers people compare. */
function LeadModel({ model }: { model: ModelFact }) {
  const [languageCount, languageNoun] = splitLanguages(model);
  return (
    <article className={s.lead}>
      <p className={s.tags}>
        <span>Default</span>
        {model.chip ? <>{" "}<span>{model.chip}</span></> : null}
      </p>
      <div>
        <h4>{model.name}</h4>
        <p className={s.best}>{model.bestFor}</p>
      </div>
      <dl className={s.facts}>
        <div>
          <dt>{languageNoun}, detected automatically</dt>
          <dd>{languageCount}</dd>
        </div>
        <div>
          <dt>download, once</dt>
          <dd>{formatDownloadSize(model) ?? "—"}</dd>
        </div>
        <div>
          <dt>quality score out of 10</dt>
          <dd>
            <span aria-hidden="true">{formatQuality(model)}</span>
            <span className="sr-only">{spokenQuality(model)}</span>
          </dd>
        </div>
      </dl>
    </article>
  );
}

function Quality({ model }: { model: ModelFact }) {
  const style: MeterVars = { "--q": `${model.quality * 10}%` };
  return (
    <span className="qmeter">
      <span className="qmeter__val" aria-hidden="true">{formatQuality(model)}</span>
      <span className="sr-only">Quality score {spokenQuality(model)} out of 10</span>
      <span className="qmeter__bar" aria-hidden="true">
        <i style={style} />
      </span>
    </span>
  );
}

export function Models() {
  const local = localModels();
  const lead = defaultModel();
  const others = local.filter((model) => model.id !== lead.id);
  const otherLanguages = joinNames([...new Set(others.map((model) => model.languagesInApp))]);
  const cloud = cloudModels();
  const priceNotes = [...new Set(cloud.flatMap((m) => (m.priceNote ? [m.priceNote] : [])))];
  // Phones list cloud models by score (CSS `order`), so the fold keeps the best six.
  const cloudRank = new Map([...cloud].sort(byScore).map((model, i) => [model.id, i]));

  return (
    <section className="section section--band" id="models" aria-labelledby="models-title">
      <div className="wrap">
        <div className="sec-head sec-head--split">
          <p className="kicker kicker--ch">
            <span className="kicker__n" aria-hidden="true">04</span>
            <span>Chapter four · {MODEL_CATALOG.length} models</span>
          </p>
          <h2 id="models-title">Pick the speech-to-text model that fits the job.</h2>
          <p className="lede">
            {countWord(local.length)} models run on your Mac, so your audio never leaves it, and once downloaded
            they keep working with the network off. {countWord(cloud.length)}{" "}
            more are optional cloud models on your own API key. Switch in Settings&nbsp;→&nbsp;Models whenever the trade-off changes&nbsp;— a quick note is not
            the same job as an hour-long call.
          </p>
        </div>

        <h3 className="models__h">On this Mac · free, audio stays local</h3>
        <LeadModel model={lead} />

        <div className={s.head}>
          <h4>Switch to Whisper when…</h4>
          <p>{otherLanguages}, detected automatically</p>
          <p aria-hidden="true">Quality</p>
          <p aria-hidden="true">Download</p>
        </div>
        <ul role="list">
          {others.map((model) => (
            <li className={s.row} key={model.id}>
              <span className={s.why}>{model.switchWhen ?? model.bestFor}</span>
              <span className={s.name}>
                {model.name}
                {model.chip ? (
                  <span className="tag"><i aria-hidden="true" />{model.chip}</span>
                ) : null}
              </span>
              <Quality model={model} />
              <span className={s.download}>
                {formatDownloadSize(model) ?? "—"}
                <span className="sr-only"> download</span>
              </span>
            </li>
          ))}
        </ul>
        <p className="models__src">
          <strong>Offline?</strong> {WHISPER_OFFLINE_NOTE}
        </p>

        <div className="cloud">
          <div className="cloud__head">
            <h3>Optional cloud models</h3>
            <p className="muted">
              Bring your own API key&nbsp;· billed by the provider&nbsp;· off unless you choose one
            </p>
          </div>
          <p className="cloud__lede">
            Audio goes straight from your Mac to the provider you pick, {CLOUD_PROVIDERS_OR}, which detects the
            language on its side (99+ languages at OpenAI, 99 for Groq’s hosted Whisper, 90+ at ElevenLabs).{" "}
            <span className="badge badge--live">Live</span> models stream your audio while you
            speak. In the Large dictation HUD, {joinNames(liveTextModelNames("word by word"))} shows the words one by one,
            while {joinNames(liveTextModelNames("phrase by phrase"))} add each phrase after a short pause;{" "}
            {joinNames(liveOnStopModelNames())} shows its text only when you stop.
          </p>
          {/* Phones show this one line instead; each live model's own note keeps its cadence. */}
          <p className="cloud__lede cloud__lede--short">
            Audio goes straight from your Mac to {CLOUD_PROVIDERS_OR} on your key, and the provider detects the
            language. <span className="badge badge--live">Live</span> models stream your audio while you speak.
          </p>
          <CloudModelList id="cloud-models" total={cloud.length}>
            {cloud.map((model) => {
              const rank = cloudRank.get(model.id) ?? 0;
              const note = cloudNote(model);
              return (
                <li
                  className={rank < PHONE_CLOUD_VISIBLE ? "cm" : "cm cm--extra"}
                  key={model.id}
                  style={{ "--rank": rank } as RankVars}
                >
                  <span className="cm__name">
                    {model.name}
                    {model.live ? <span className="badge badge--live">Live</span> : null}
                    {model.chip === "Most accurate" ? (
                      <span className="tag"><i aria-hidden="true" />{model.chip}</span>
                    ) : null}
                  </span>
                  <span className="cm__meta">
                    <span>{model.provider}</span>
                    <span>{formatPrice(model)}</span>
                  </span>
                  <Quality model={model} />
                  {/* Phones hide the generic note; the distinctive ones (live cadence, speaker labels) stay. */}
                  <span className={note === CLOUD_NOTE_DEFAULT ? "cm__note cm__note--default" : "cm__note"}>{note}</span>
                </li>
              );
            })}
          </CloudModelList>
        </div>

        <p className="models__src">
          Quality scores (1–10) are derived from third-party published word error rates — Artificial Analysis AA-WER
          and the Open ASR Leaderboard, September 2026 snapshot — not from VoiceToText’s own tests. “≈” marks a score
          built on indirect evidence. The app shows the same numbers in Settings&nbsp;→&nbsp;Models, with filters and sorting.
          Prices are the providers’ list prices per hour of audio (September 2026; Groq October 2026).{" "}
          {priceNotes.join(" ")}
        </p>
        <p className="models__src">
          Not sure which local model to start with?{" "}
          <Link className="link" href="/whisper-vs-parakeet-mac">
            Compare Whisper and Parakeet on Mac
          </Link>
          .
        </p>
      </div>
    </section>
  );
}
