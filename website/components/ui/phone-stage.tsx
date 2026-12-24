import Image from "next/image";

type Shot = { src: string; alt: string; front?: boolean };

// App Store screenshots of the shipping build, 660 x 1434. Each <Image> gets the
// width it is drawn at on a wide screen (the CSS caps less the bezel), so Next
// emits a 1x/2x srcset instead of every breakpoint up to 3840.
const FRONT_WIDTH = 250;
const SIDE_WIDTH = 190;
const heightFor = (width: number) => Math.round((width * 1434) / 660);
const SHOTS: Shot[] = [
  {
    src: "/iphone/transcript.png",
    alt: "A recording on iPhone: a waveform player with playback speed, above Transcript, Summary and Action Items tabs.",
  },
  {
    src: "/iphone/recordings.png",
    alt: "Voice to Text on iPhone: recordings grouped by day, a Record button and transcript search.",
    front: true,
  },
  {
    src: "/iphone/mac-remote.png",
    alt: "The iPhone app showing a MacBook Pro that is recording, with Listen and Stop buttons.",
  },
];

/** The three screenshots, fanned. Styled by `.phones` in globals.css and not by a
 *  CSS module: the home page and /iphone both draw it, and a module they share
 *  makes Turbopack put the home page's styles in every landing page's sheet. */
export function PhoneStage({ eagerFront = false }: { eagerFront?: boolean }) {
  return (
    <div className="phones">
      {SHOTS.map(({ src, alt, front }) => {
        const width = front ? FRONT_WIDTH : SIDE_WIDTH;
        return (
          <figure key={src} className={front ? "phone phone--front" : "phone"}>
            <Image
              src={src}
              alt={alt}
              width={width}
              height={heightFor(width)}
              loading={front && eagerFront ? "eager" : undefined}
            />
          </figure>
        );
      })}
    </div>
  );
}
