import type { Metadata } from "next";
import Link from "next/link";
import { Fragment } from "react";
import type { CSSProperties, ReactNode } from "react";

import { JsonLd } from "@/components/json-ld";
import { ScrollEffects } from "@/components/scroll-effects";
import { Footer } from "@/components/sections/footer";
import { Nav } from "@/components/sections/nav";
import { StickyCta } from "@/components/sticky-cta";
import { DownloadButton } from "@/components/ui/download-button";
import { ExternalLink } from "@/components/ui/external-link";
import { Icon } from "@/components/ui/icon";
import { APP_NEEDS } from "@/lib/app-facts";
import { AUTHOR_URL, REPO_URL, SITE_URL } from "@/lib/constants";
import { formatDisplayDate, page, pageUrl, type PagePath } from "@/lib/pages";
import { PERSON_ID, SOFTWARE_ID, WEBSITE_ID, personJsonLd } from "@/lib/seo";
import { INDEXABLE_ROBOTS } from "@/lib/seo-ids";

import styles from "./seo-landing.module.css";

export type ContentCard = {
  title: string;
  body: ReactNode;
};

/** A short source excerpt, shown as plain monospace text (no highlighting). */
export type CodeSample = {
  caption: string;
  /** Shown as the block's label, e.g. "Swift". */
  language: string;
  source: string;
  /** The full file, e.g. on GitHub. Adds a "View on GitHub ↗" link. */
  href?: string;
};

/** One side of the short answer: "Choose VoiceToText if", and the reasons, each finishing that sentence. */
export type SummaryChoice = {
  title: string;
  points: ReactNode[];
};

export type ContentSection = {
  id: string;
  /** The small label above the heading. Leave it out when the title is already the plain label. */
  eyebrow?: string;
  title: string;
  intro?: ReactNode;
  /** A numbered list, for a method with an order. Rendered before the paragraphs. */
  steps?: ContentCard[];
  /** Short texts under a heading each, side by side on a wide screen. Rendered before the paragraphs. */
  topics?: ContentCard[];
  paragraphs?: ReactNode[];
  /** Rendered after the paragraphs, before any cards. */
  code?: CodeSample[];
  cards?: ContentCard[];
  note?: ReactNode;
};

/** The quiet download strip after the second content section. */
export type MidCta = {
  title: string;
  body: string;
};

const DEFAULT_MID_CTA: MidCta = {
  title: "Try it while you read.",
  body: "VoiceToText is free and open source, with no account. Dictation and meeting transcripts are made on your Mac by default.",
};

export type ComparisonTable = {
  /** Section heading. Defaults to "Compare the practical differences." (or "At a glance."). */
  title?: string;
  caption: string;
  /** Header of the row-label column. Defaults to "Decision point". */
  rowHeader?: string;
  columns: string[];
  /**
   * With more than two columns, a phone shows each row as a card. This is the index of the column
   * that says what the row is for: the card puts it right under the name, without its column label.
   */
  leadColumn?: number;
  rows: Array<{
    label: string;
    cells: ReactNode[];
  }>;
  note?: ReactNode;
};

export type SourceLink = {
  label: string;
  href: string;
  detail: string;
};

export type Crumb = { name: string; path: PagePath };

export type RelatedLink = {
  href: PagePath;
  title: string;
  description: string;
};

/** Plain text on purpose: the same strings are the visible answers and the FAQPage JSON-LD. */
export type LandingFaqEntry = {
  question: string;
  answer: string;
};

export type SeoLandingConfig = {
  /** Also the key into lib/pages.ts, which supplies every date the page shows or emits. */
  path: PagePath;
  /**
   * Optional middle breadcrumb (e.g. the /compare hub), rendered as a link and
   * emitted as the second BreadcrumbList item. The URL itself does not change.
   */
  parent?: Crumb;
  title: string;
  description: string;
  breadcrumb: string;
  eyebrow: string;
  /** Honest estimate of the main content at ~230 words per minute, e.g. "6 min". */
  readingTime: string;
  h1: string;
  lead: string;
  heroPoints: string[];
  summaryTitle: string;
  /** The short answer as lists side by side, one for each product. `summary` is then the line under them. */
  summaryChoices?: SummaryChoice[];
  summary?: ReactNode;
  /** Compact table shown right after the short answer, for readers who only want the verdict. */
  atAGlance?: ComparisonTable;
  sections: ContentSection[];
  comparison?: ComparisonTable;
  faq?: LandingFaqEntry[];
  faqTitle?: string;
  sources?: SourceLink[];
  related: RelatedLink[];
  /** Publisher disclosure shown under the byline, e.g. on pages comparing VoiceToText with a competitor. */
  disclosure?: ReactNode;
  /**
   * The download strip after the second content section, on pages with three or
   * more sections. Undefined uses the default copy; false leaves it out.
   */
  midCta?: MidCta | false;
  ctaTitle: string;
  ctaBody: string;
  analyticsPlacement: string;
};

/** Shared metadata for every SeoLandingPage route, so canonical, og:url and dates all come from config.path. */
export function landingMetadata(
  config: SeoLandingConfig,
  twitter: { title: string; description: string },
): Metadata {
  const { published, modified } = page(config.path);
  return {
    title: config.title,
    description: config.description,
    alternates: { canonical: config.path },
    robots: INDEXABLE_ROBOTS,
    openGraph: {
      type: "article",
      url: pageUrl(config.path),
      siteName: "VoiceToText",
      title: config.title,
      description: config.description,
      locale: "en_US",
      publishedTime: published,
      modifiedTime: modified,
      authors: [AUTHOR_URL],
    },
    twitter: { card: "summary_large_image", ...twitter },
  };
}

export function breadcrumbJsonLd(path: PagePath, name: string, parent?: Crumb) {
  const url = pageUrl(path);
  return {
    "@context": "https://schema.org",
    "@type": "BreadcrumbList",
    "@id": `${url}#breadcrumb`,
    itemListElement: [
      { name: "Home", item: `${SITE_URL}/` },
      ...(parent ? [{ name: parent.name, item: pageUrl(parent.path) }] : []),
      { name, item: url },
    ].map((crumb, index) => ({ "@type": "ListItem", position: index + 1, ...crumb })),
  };
}

export function faqPageJsonLd(path: PagePath, faq: readonly LandingFaqEntry[]) {
  const url = pageUrl(path);
  return {
    "@context": "https://schema.org",
    "@type": "FAQPage",
    "@id": `${url}#faq`,
    url,
    isPartOf: { "@id": `${url}#webpage` },
    mainEntity: faq.map(({ question, answer }) => ({
      "@type": "Question",
      name: question,
      acceptedAnswer: { "@type": "Answer", text: answer },
    })),
  };
}

function schemas(config: SeoLandingConfig) {
  const url = pageUrl(config.path);
  const { published, modified } = page(config.path);

  const breadcrumb = breadcrumbJsonLd(config.path, config.breadcrumb, config.parent);

  const article = {
    "@context": "https://schema.org",
    "@type": "Article",
    "@id": `${url}#article`,
    headline: config.h1,
    description: config.description,
    url,
    datePublished: published,
    dateModified: modified,
    inLanguage: "en",
    author: { "@id": PERSON_ID },
    publisher: { "@id": PERSON_ID },
    image: {
      "@type": "ImageObject",
      // The route's own opengraph-image.tsx; every landing route ships one.
      url: `${url}/opengraph-image`,
      width: 1200,
      height: 630,
    },
    isPartOf: { "@id": WEBSITE_ID },
    about: { "@id": SOFTWARE_ID },
    mainEntityOfPage: { "@id": `${url}#webpage` },
  };

  const webPage = {
    "@context": "https://schema.org",
    "@type": "WebPage",
    "@id": `${url}#webpage`,
    name: config.title,
    description: config.description,
    url,
    datePublished: published,
    dateModified: modified,
    inLanguage: "en",
    isPartOf: { "@id": WEBSITE_ID },
    about: { "@id": SOFTWARE_ID },
    author: { "@id": PERSON_ID },
    breadcrumb: { "@id": `${url}#breadcrumb` },
    mainEntity: { "@id": `${url}#article` },
  };

  const faqPage = config.faq?.length ? faqPageJsonLd(config.path, config.faq) : null;

  return { article, webPage, breadcrumb, faqPage };
}

export function Breadcrumbs({ current, parent }: { current: string; parent?: Crumb }) {
  return (
    <nav className="breadcrumb" aria-label="Breadcrumb">
      <ol role="list">
        <li><Link href="/">Home</Link></li>
        {parent ? (
          <li><Link href={parent.path}>{parent.name}</Link></li>
        ) : null}
        <li aria-current="page">{current}</li>
      </ol>
    </nav>
  );
}

export function Byline({ path }: { path: PagePath }) {
  const { published, modified } = page(path);
  return (
    <p className={styles.byline}>
      Written by{" "}
      <a href={AUTHOR_URL} rel="author">Gurgen Abagyan</a>
      {modified !== published ? (
        <>
          {" "}· Updated <time dateTime={modified}>{formatDisplayDate(modified)}</time>
          {" "}· First published <time dateTime={published}>{formatDisplayDate(published)}</time>
        </>
      ) : (
        <> · Published <time dateTime={published}>{formatDisplayDate(published)}</time></>
      )}
    </p>
  );
}

/** The title gets `${id}-title`, the id its section's aria-labelledby points at. */
export function ChapterHeader({
  id,
  label,
  title,
  intro,
}: {
  id: string;
  label?: string;
  title: string;
  intro?: ReactNode;
}) {
  return (
    <header className={styles.chapterHeader}>
      {label ? <p className={styles.sectionLabel}>{label}</p> : null}
      <h2 className={styles.sectionTitle} id={`${id}-title`}>{title}</h2>
      {intro ? <div className={styles.sectionIntro}>{intro}</div> : null}
    </header>
  );
}

export function CardGrid({ cards }: { cards: readonly ContentCard[] }) {
  return (
    <div className={styles.cards}>
      {cards.map((card, index) => (
        <article className={styles.card} key={card.title}>
          <span className={styles.cardIndex} aria-hidden="true">
            {String(index + 1).padStart(2, "0")}
          </span>
          <h3>{card.title}</h3>
          <p>{card.body}</p>
        </article>
      ))}
    </div>
  );
}

export function FaqList({ faq }: { faq: readonly LandingFaqEntry[] }) {
  return (
    <div className={`faq__list ${styles.faqList}`}>
      {faq.map(({ question, answer }) => (
        <details key={question} className="faq-item">
          <summary className="faq-item__q">
            <span>{question}</span>
            <Icon name="chevron-down" className="faq-item__chevron" />
          </summary>
          <p className="faq-item__a">{answer}</p>
        </details>
      ))}
    </div>
  );
}

export function RelatedGrid({ related }: { related: readonly RelatedLink[] }) {
  return (
    <div className={styles.relatedGrid}>
      {related.map((link) => (
        <Link className={styles.relatedCard} href={link.href} key={link.href}>
          <h3>{link.title}</h3>
          <p>{link.description}</p>
          <span className={styles.relatedArrow}>Read the guide →</span>
        </Link>
      ))}
    </div>
  );
}

/**
 * On a phone the table gives up its columns (seo-landing.module.css). Two columns become a pair: the
 * row's label on a line of its own, the two cells side by side under it, the column names pinned at the
 * top. More than two become cards, where each cell carries its own column name. Changing `display` takes
 * a table's meaning away from some screen readers, so every part says its role.
 */
export function ComparisonTableView({
  table,
  labelledBy,
  compact = false,
}: {
  table: ComparisonTable;
  labelledBy: string;
  compact?: boolean;
}) {
  const captionId = `${labelledBy}-caption`;
  const cols = table.columns.length;
  const phone = cols <= 2 ? styles.phonePair : styles.phoneCards;
  return (
    <>
      <p className={styles.scrollHint} id={captionId}>
        {table.caption}
        <span className={styles.swipeHint}> Swipe sideways to see every column.</span>
      </p>
      <div
        className={styles.tableWrap}
        tabIndex={0}
        role="region"
        aria-labelledby={labelledBy}
        aria-describedby={captionId}
      >
        <table
          className={`${styles.comparisonTable} ${phone}${compact ? ` ${styles.compactTable}` : ""}`}
          // Long answers get the card's full width; the short figures of a wider table go two by two.
          data-cells={cols > 3 ? "short" : undefined}
          style={{ "--cols": cols } as CSSProperties}
          role="table"
        >
          <caption className="sr-only">{table.caption}</caption>
          <thead role="rowgroup">
            <tr role="row">
              <th scope="col" role="columnheader">{table.rowHeader ?? "Decision point"}</th>
              {table.columns.map((column) => <th scope="col" role="columnheader" key={column}>{column}</th>)}
            </tr>
          </thead>
          <tbody role="rowgroup">
            {table.rows.map((row) => (
              <tr role="row" key={row.label}>
                <th scope="row" role="rowheader">{row.label}</th>
                {row.cells.map((cell, cellIndex) => (
                  <td role="cell" data-lead={cellIndex === table.leadColumn || undefined} key={cellIndex}>
                    {cols > 2 && cellIndex !== table.leadColumn ? (
                      <span className={styles.cellLabel} aria-hidden="true">{table.columns[cellIndex]}</span>
                    ) : null}
                    {cell}
                  </td>
                ))}
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {table.note ? <aside className={styles.note}>{table.note}</aside> : null}
    </>
  );
}

function CodeSampleView({ sample }: { sample: CodeSample }) {
  return (
    <figure className={styles.codeFigure}>
      <figcaption className={styles.codeCaption}>
        <span className={styles.codeCaptionText}>{sample.caption}</span>
        <span className={styles.codeMeta}>
          <span className={styles.codeLanguage}>{sample.language}</span>
          {sample.href ? (
            <ExternalLink className={styles.codeLink} href={sample.href}>
              View on GitHub{"\u00a0"}↗
            </ExternalLink>
          ) : null}
        </span>
      </figcaption>
      <pre
        className={styles.codeBlock}
        tabIndex={0}
        role="region"
        aria-label={`${sample.language} code: ${sample.caption}`}
      >
        <code>{sample.source.replace(/^\n+|\s+$/g, "")}</code>
      </pre>
    </figure>
  );
}

function MidCtaStrip({ cta, placement }: { cta: MidCta; placement: string }) {
  return (
    <div className={styles.midCtaWrap} data-download-cta>
      <div className="container">
        <aside className={styles.midCta} aria-label="Download VoiceToText">
          <div className={styles.midCtaText}>
            <p className={styles.midCtaTitle}>{cta.title}</p>
            <p className={styles.midCtaBody}>{cta.body}</p>
          </div>
          <DownloadButton placement={placement} size="md" className={styles.midCtaButton} />
        </aside>
      </div>
    </div>
  );
}

function PageSection({ section, index }: { section: ContentSection; index: number }) {
  const steps = section.steps?.length ? (
    <ol className={styles.steps} role="list">
      {section.steps.map((step, stepIndex) => (
        <li key={step.title}>
          <span className={styles.stepNumber} aria-hidden="true">{stepIndex + 1}</span>
          <div>
            <h3>{step.title}</h3>
            <p>{step.body}</p>
          </div>
        </li>
      ))}
    </ol>
  ) : null;
  const paragraphs = section.paragraphs?.length ? (
    <div className={styles.paragraphs}>
      {section.paragraphs.map((paragraph, paragraphIndex) => (
        <p key={paragraphIndex}>{paragraph}</p>
      ))}
    </div>
  ) : null;
  const note = section.note ? <aside className={styles.note}>{section.note}</aside> : null;
  // A prose-only chapter with a note sets the note beside the paragraphs on wide screens.
  const proseWithNote = Boolean(paragraphs && note && !section.cards?.length && !section.topics?.length);

  return (
    <section
      className={`${styles.chapter}${index % 2 === 1 ? ` ${styles.chapterAlt}` : ""}`}
      id={section.id}
      aria-labelledby={`${section.id}-title`}
    >
      <div className={`container ${styles.content}`}>
        <ChapterHeader id={section.id} label={section.eyebrow} title={section.title} intro={section.intro} />

        {section.topics?.length ? (
          <div className={styles.topics}>
            {section.topics.map((topic) => (
              <div key={topic.title}>
                <h3>{topic.title}</h3>
                <p>{topic.body}</p>
              </div>
            ))}
          </div>
        ) : null}

        {proseWithNote ? (
          <div className={styles.prose}>
            <div>
              {steps}
              {paragraphs}
            </div>
            {note}
          </div>
        ) : (
          <>
            {steps}
            {paragraphs}
          </>
        )}

        {section.code?.length ? (
          <div className={styles.codeList}>
            {section.code.map((sample, sampleIndex) => (
              <CodeSampleView sample={sample} key={sampleIndex} />
            ))}
          </div>
        ) : null}

        {section.cards?.length ? <CardGrid cards={section.cards} /> : null}

        {proseWithNote ? null : note}
      </div>
    </section>
  );
}

export function SeoLandingPage({ config }: { config: SeoLandingConfig }) {
  const { article, webPage, breadcrumb, faqPage } = schemas(config);
  const { sourcesReviewed } = page(config.path);

  // The optional blocks after the content sections keep the sections'
  // alternating band going, whichever of them a page includes.
  const tail = [
    config.comparison ? "comparison" : null,
    config.faq?.length ? "faq" : null,
    config.sources?.length ? "sources" : null,
    "related",
  ].filter(Boolean);
  const tailStartsBanded = config.sections.length % 2 === 1;
  const band = (block: string) =>
    (tail.indexOf(block) % 2 === 0) === tailStartsBanded ? ` ${styles.chapterAlt}` : "";
  // Not a section: it sits outside the band count, after the always-banded second section.
  const midCta =
    config.midCta === false || config.sections.length < 3 ? null : (config.midCta ?? DEFAULT_MID_CTA);

  return (
    <>
      <JsonLd data={article} />
      <JsonLd data={webPage} />
      <JsonLd data={breadcrumb} />
      {faqPage ? <JsonLd data={faqPage} /> : null}
      <JsonLd data={personJsonLd} />

      <Nav linkPrefix="/" current={config.path} parent={config.parent?.path} />
      <main id="main" tabIndex={-1}>
        <article className={styles.article}>
          <header className={styles.hero} id="top" aria-labelledby="page-title">
            <div className={`container ${styles.heroInner}`}>
              <Breadcrumbs current={config.breadcrumb} parent={config.parent} />
              <p className={styles.eyebrow}>
                <span className={styles.eyebrowDot} aria-hidden="true" />
                {config.eyebrow} · {config.readingTime}
              </p>
              <h1 className={styles.title} id="page-title">{config.h1}</h1>
              <p className={styles.lead}>{config.lead}</p>
              {/* `hero__ctas` is the hook StickyCta watches to know the hero CTA has scrolled away. */}
              <div className={`hero__ctas ${styles.heroActions}`}>
                <DownloadButton placement={`${config.analyticsPlacement}_hero`} />
                <a className="btn btn--secondary btn--lg" href="#answer">
                  <span>Read the short answer</span>
                  <Icon name="arrow-right" />
                </a>
              </div>
              <p className={styles.needs}>{APP_NEEDS}</p>
              <Byline path={config.path} />
              {config.disclosure ? (
                <aside className={styles.disclosure} aria-label="Publisher disclosure">
                  <strong>Publisher disclosure.</strong> {config.disclosure}
                </aside>
              ) : null}
              <ul className={styles.heroPoints} role="list">
                {config.heroPoints.map((point) => <li key={point}>{point}</li>)}
              </ul>
            </div>
          </header>

          <section className={styles.chapter} id="answer" aria-labelledby="answer-title">
            <div className={`container ${styles.content}`}>
              <div className={styles.summary}>
                <h2 id="answer-title">{config.summaryTitle}</h2>
                {config.summaryChoices?.length ? (
                  <div className={styles.choices}>
                    {config.summaryChoices.map((choice) => (
                      <div key={choice.title}>
                        <h3>{choice.title}</h3>
                        <ul role="list">
                          {choice.points.map((point, pointIndex) => <li key={pointIndex}>{point}</li>)}
                        </ul>
                      </div>
                    ))}
                  </div>
                ) : null}
                {config.summary ? <p>{config.summary}</p> : null}
              </div>
            </div>
          </section>

          {config.atAGlance ? (
            <section
              className={`${styles.chapter} ${styles.glance}`}
              id="at-a-glance"
              aria-labelledby="at-a-glance-title"
            >
              <div className={`container ${styles.content}`}>
                <h2 className={styles.glanceTitle} id="at-a-glance-title">
                  {config.atAGlance.title ?? "At a glance."}
                </h2>
                <ComparisonTableView table={config.atAGlance} labelledBy="at-a-glance-title" compact />
              </div>
            </section>
          ) : null}

          {config.sections.map((section, index) => (
            <Fragment key={section.id}>
              <PageSection section={section} index={index} />
              {index === 1 && midCta ? (
                <MidCtaStrip cta={midCta} placement={`${config.analyticsPlacement}_mid`} />
              ) : null}
            </Fragment>
          ))}

          {config.comparison ? (
            <section className={`${styles.chapter}${band("comparison")}`} id="comparison" aria-labelledby="comparison-title">
              <div className={`container ${styles.content}`}>
                <ChapterHeader
                  id="comparison"
                  label="Side-by-side"
                  title={config.comparison.title ?? "Compare the practical differences."}
                />
                <ComparisonTableView table={config.comparison} labelledBy="comparison-title" />
              </div>
            </section>
          ) : null}

          {config.faq?.length ? (
            <section className={`${styles.chapter}${band("faq")}`} id="faq" aria-labelledby="faq-title">
              <div className={`container ${styles.content}`}>
                <ChapterHeader id="faq" label="FAQ" title={config.faqTitle ?? "Common questions."} />
                <FaqList faq={config.faq} />
              </div>
            </section>
          ) : null}

          {config.sources?.length ? (
            <section className={`${styles.chapter}${band("sources")}`} id="sources" aria-labelledby="sources-title">
              <div className={`container ${styles.content}`}>
                <ChapterHeader
                  id="sources"
                  label="Primary sources"
                  title="Check the claims at the source."
                  intro={
                    sourcesReviewed ? (
                      <>
                        Product behavior changes. These official pages were reviewed on{" "}
                        <time dateTime={sourcesReviewed}>{formatDisplayDate(sourcesReviewed)}</time>.
                      </>
                    ) : null
                  }
                />
                <ul className={styles.sourceList} role="list">
                  {config.sources.map((source) => (
                    <li className={styles.sourceItem} key={source.href}>
                      <ExternalLink href={source.href}>{source.label}{"\u00a0"}↗</ExternalLink>
                      <p>{source.detail}</p>
                    </li>
                  ))}
                </ul>
              </div>
            </section>
          ) : null}

          <section className={`${styles.chapter}${band("related")}`} aria-labelledby="related-title">
            <div className={`container ${styles.content}`}>
              <ChapterHeader id="related" label="Keep exploring" title="Related Mac voice-to-text guides." />
              <RelatedGrid related={config.related} />
            </div>
          </section>

          <section className={styles.finalCta} aria-labelledby="final-cta-title" data-download-cta>
            <div className="container">
              <h2 id="final-cta-title">{config.ctaTitle}</h2>
              <p>{config.ctaBody}</p>
              <div className={styles.finalActions}>
                <DownloadButton
                  placement={`${config.analyticsPlacement}_bottom`}
                  label="Download VoiceToText"
                />
                <ExternalLink
                  className="btn btn--secondary btn--lg"
                  href={REPO_URL}
                  data-analytics-event="github_outbound"
                  data-analytics-placement={`${config.analyticsPlacement}_bottom`}
                >
                  <Icon name="github" />
                  <span>Inspect the source</span>
                </ExternalLink>
              </div>
              <p className={styles.needs}>{APP_NEEDS}</p>
            </div>
          </section>
        </article>
      </main>
      <Footer linkPrefix="/" />
      <StickyCta />
      <ScrollEffects />
    </>
  );
}
