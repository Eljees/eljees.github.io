"""Collect public GitHub activity for the portfolio. Requires Python 3.9+ and gh."""
import json
import subprocess
import time
from collections import Counter
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta, timezone

AUTHOR = "Eljees"
SECOND = timedelta(seconds=1)
QUERY = """
query($login: String!, $start: DateTime!, $end: DateTime!) {
  user(login: $login) {
    contributionsCollection(from: $start, to: $end) {
      startedAt
      endedAt
      totalRepositoriesWithContributedCommits
      totalCommitContributions
      commitContributionsByRepository(maxRepositories: 100) {
        repository { id visibility }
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


def github_time(value):
    return datetime.fromisoformat(value.replace("Z", "+00:00"))


def utc_timestamp(value):
    return value.strftime("%Y-%m-%dT%H:%M:%SZ")


def commit_interval(start, end):
    response = api(
        "graphql", "-f", f"query={QUERY}", "-f", f"login={AUTHOR}",
        "-f", f"start={utc_timestamp(start)}", "-f", f"end={utc_timestamp(end)}",
    )
    if response.get("errors"):
        raise ValueError("GitHub GraphQL returned incomplete contribution data")
    collection = response["data"]["user"]["contributionsCollection"]
    if github_time(collection["startedAt"]) != start or github_time(collection["endedAt"]) != end:
        raise ValueError("GitHub did not return the requested contribution interval")
    rows = collection["commitContributionsByRepository"]
    row_ids = {row["repository"]["id"] for row in rows}
    if (len(row_ids) != len(rows)
            or len(rows) != collection["totalRepositoriesWithContributedCommits"]
            or sum(r["contributions"]["totalCount"] for r in rows) != collection["totalCommitContributions"]):
        # The GraphQL breakdown caps the number of repositories in one response.
        # Split at a UTC day boundary and keep checking the independent totals.
        midpoint = start + (end - start) / 2
        boundary = midpoint.replace(hour=0, minute=0, second=0, microsecond=0)
        if boundary <= start:
            boundary += timedelta(days=1)
        if not start < boundary <= end:
            raise ValueError("Incomplete contribution breakdown for a single UTC day")
        return commit_interval(start, boundary - SECOND) + commit_interval(boundary, end)
    return Counter({row["repository"]["id"]: row["contributions"]["totalCount"]
                    for row in rows if row["repository"]["visibility"] == "PUBLIC"})


def public_commits(start, end):
    contributions = Counter()
    while start <= end:
        next_year = datetime(start.year + 1, 1, 1, tzinfo=timezone.utc)
        contributions.update(commit_interval(start, min(next_year - SECOND, end)))
        start = next_year
    return sum(contributions.values()), len(contributions)


def repo_pushes(repo, end):
    events = pages(f"repos/{repo}/activity?actor={AUTHOR}&per_page=100")
    if len({event["id"] for event in events}) != len(events):
        raise ValueError(f"Duplicate events for {repo}")
    counts = Counter()
    earliest = None
    for event in events:
        if event["actor"]["login"].casefold() != AUTHOR.casefold():
            raise ValueError(f"Unexpected actor in activity for {repo}")
        timestamp = event["timestamp"]
        if timestamp <= end and event["activity_type"] in ("push", "force_push"):
            counts[event["activity_type"]] += 1
            earliest = min(earliest, timestamp) if earliest else timestamp
    return counts, earliest


def collect(end):
    account = api(f"users/{AUTHOR}")
    created = github_time(account["created_at"])
    commits, commit_repos = public_commits(created, end)
    repos = pages(f"users/{AUTHOR}/repos?type=owner&per_page=100&sort=full_name")
    names = {r["full_name"] for r in repos if r["visibility"] == "public"
             and r["owner"]["login"].casefold() == AUTHOR.casefold()}
    if not names or len(names) != len(repos) or len(names) != api(f"users/{AUTHOR}")["public_repos"]:
        raise ValueError("Incomplete or mixed public repository list")
    # Read all available pages without a date filter. GitHub does not guarantee
    # a lifetime activity log; the first observed event is not a coverage claim.
    as_of = utc_timestamp(end)
    with ThreadPoolExecutor(max_workers=5) as pool:
        results = list(pool.map(lambda name: repo_pushes(name, as_of), sorted(names)))
    ordinary = sum(counts["push"] for counts, _ in results)
    forced = sum(counts["force_push"] for counts, _ in results)
    return {
        "as_of_utc": as_of,
        "account_created_at": utc_timestamp(created),
        "commit_contributions": commits,
        "commit_repositories": commit_repos,
        "pushes": ordinary + forced,
        "force_pushes": forced,
        "push_repositories": sum(bool(counts) for counts, _ in results),
        "public_repositories_checked": len(names),
        "push_history_scope": "available_repository_activity_without_date_filter",
        "earliest_recorded_push_at": min((first for _, first in results if first), default=None),
    }


if __name__ == "__main__":
    print(json.dumps(collect(datetime.now(timezone.utc).replace(microsecond=0))))
