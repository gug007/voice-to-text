import Image from "next/image";

import { ISSUES_URL, REPO_URL } from "@/lib/constants";
import { getContributors } from "@/lib/contributors";
import { ExternalLink } from "@/components/ui/external-link";
import { Icon } from "@/components/ui/icon";

import s from "./contributors.module.css";

function commitLabel(count: number) {
  return count === 1 ? "1 commit" : `${count.toLocaleString("en-US")} commits`;
}

export async function Contributors() {
  const contributors = await getContributors();

  return (
    <section className="section section--band" id="contributors" aria-labelledby="contributors-title">
      <div className="wrap">
        <div className="sec-head sec-head--split">
          <p className="kicker">Aside &middot; who builds it</p>
          <h2 id="contributors-title">Built in public, by these people.</h2>
          <p className="lede">
            Every commit, issue, and release happens in the open on GitHub. These are the contributors
            who have shipped code to the project so far.
          </p>
        </div>

        <ul className={s.people} role="list">
          {contributors.map(({ login, url, avatarUrl, contributions }) => (
            <li key={login}>
              <ExternalLink className={s.person} href={url}>
                <Image className={s.avatar} src={avatarUrl} width={26} height={26} alt="" />
                <span className={s.who}>
                  <span>@{login}</span>
                  <span className={s.what}>{commitLabel(contributions)}</span>
                </span>
              </ExternalLink>
            </li>
          ))}
          <li>
            <ExternalLink className={s.person} href={REPO_URL}>
              <span className={s.plus} aria-hidden="true">+</span>
              <span className={s.who}>
                <span>You?</span>
                <span className={s.what}>Open a pull request</span>
              </span>
            </ExternalLink>
          </li>
        </ul>

        <div className={s.foot}>
          <p className={s.invite}>
            <b>Pull requests are welcome.</b> The repo, the issues, and every release live on GitHub.
          </p>
          <div className={s.cta}>
            <ExternalLink className="link" href={ISSUES_URL}>
              Report an issue
            </ExternalLink>
            <ExternalLink
              className="btn btn--ghost"
              href={REPO_URL}
              data-analytics-event="github_outbound"
              data-analytics-placement="contributors"
            >
              <Icon name="github" />
              <span>Contribute on GitHub</span>
            </ExternalLink>
          </div>
        </div>
      </div>
    </section>
  );
}
