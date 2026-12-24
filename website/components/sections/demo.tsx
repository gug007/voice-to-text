import { DemoPlayer } from "@/components/demo-player";
import styles from "@/components/demo.module.css";
import { DEMO_SPEED_LABEL, DEMO_TAKE } from "@/lib/demo-take";

export function Demo() {
  return (
    <section className="section ink" id="demo" aria-labelledby="demo-title">
      <div className="wrap">
        <div className={styles.head}>
          <p className="kicker kicker--ch">Prologue &middot; one take, {DEMO_SPEED_LABEL}</p>
          <h2 id="demo-title">One dictation, start to paste.</h2>
          <p className={`lede ${styles.lede}`}>
            A screen recording in {DEMO_TAKE.app}. The clip is silent, so the line under it shows what was said.
          </p>
        </div>

        <DemoPlayer />
      </div>
    </section>
  );
}
