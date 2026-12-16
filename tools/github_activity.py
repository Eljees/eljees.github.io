"""Collect public GitHub activity for the portfolio. Requires Python 3.9+ and gh."""
import json
import subprocess
import sys
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timezone

AUTHOR = "Eljees"
QUERY = """
query($login: String!, $start: DateTime!, $end: DateTime!) {
  user(login: $login) {
    contributionsCollection(from: $start, to: $end) {
      totalRepositoriesWithContributedCommits
      totalCommitContributions
      commitContributionsByRepository(maxRepositories: 100) {
        repository { visibility }
        contributions { totalCount }
      }
    }
  }
}
"""


def api(endpoint, *args):
    for delay in (0, 2, 6):
        if delay:
            time.sleep(delay)
        result = subprocess.run(
            ["gh", "api", endpoint, *args], capture_output=True, timeout=90
        )
        if result.returncode == 0:
            return json.loads(result.stdout)
        if b"HTTP 5" not in result.stderr and b"timeout" not in result.stderr.lower():
            break
    raise RuntimeError(f"GitHub request failed for {endpoint}")


def pages(endpoint):
    data = api(endpoint, "--paginate", "--slurp")
    if not data or not all(isinstance(page, list) for page in data):
        raise ValueError(f"Invalid GitHub response for {endpoint}")
    return [row for page in data for row in page]


def public_commits(start, end):
    response = api("graphql", "-f", f"query={QUERY}", "-f", f"login={AUTHOR}",
                   "-f", f"start={start}", "-f", f"end={end}")
    collection = response["data"]["user"]["contributionsCollection"]
    rows = collection["commitContributionsByRepository"]
    if (response.get("errors") or len(rows) != collection["totalRepositoriesWithContributedCommits"]
            or sum(r["contributions"]["totalCount"] for r in rows) != collection["totalCommitContributions"]):
        raise ValueError("Incomplete commit breakdown. Split the date range before publishing.")
    public = [row for row in rows if row["repository"]["visibility"] == "PUBLIC"]
    return sum(row["contributions"]["totalCount"] for row in public), len(public)


def repo_pushes(repo, start, end):
    events = pages(f"repos/{repo}/activity?actor={AUTHOR}&time_period=year&per_page=100")
    if len({e["id"] for e in events}) != len(events):
        raise ValueError(f"Duplicate events for {repo}")
    counts = Counter()
    for event in events:
        if event["actor"]["login"].casefold() != AUTHOR.casefold():
            raise ValueError(f"Unexpected actor in activity for {repo}")
        if start <= event["timestamp"] <= end and event["activity_type"] in ("push", "force_push"):
            counts[event["activity_type"]] += 1
    return counts


def collect(start):
    end = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    commits, commit_repos = public_commits(start + "T00:00:00Z", end)
    repos = pages(f"users/{AUTHOR}/repos?type=owner&per_page=100&sort=full_name")
    names = {r["full_name"] for r in repos if r["visibility"] == "public"
             and r["owner"]["login"].casefold() == AUTHOR.casefold()}
    if not names or len(names) != len(repos) or len(names) != api(f"users/{AUTHOR}")["public_repos"]:
        raise ValueError("Incomplete or mixed public repository list")
    # The user timeline is truncated. Read the activity of each public repository,
    # including forks. GitHub counts branch creation and PR merges separately.
    with ThreadPoolExecutor(max_workers=3) as pool:
        results = list(pool.map(lambda name: repo_pushes(name, start, end), sorted(names)))
    ordinary = sum(c["push"] for c in results)
    forced = sum(c["force_push"] for c in results)
    return {
        "as_of_utc": end,
        "commit_contributions": commits,
        "commit_repositories": commit_repos,
        "pushes": ordinary + forced,
        "force_pushes": forced,
        "push_repositories": sum(bool(c) for c in results),
        "public_repositories_checked": len(names),
    }


if __name__ == "__main__":
    print(json.dumps(collect(sys.argv[1])))
