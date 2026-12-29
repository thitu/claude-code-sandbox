# claude-code-sandbox

A Debian container for running [Claude Code](https://claude.com/claude-code) with
`--dangerously-skip-permissions` away from your host. It comes with:

- JDK 17 and 25 (Temurin), Maven, Node.js 24, pnpm
- git (with commit and tag signing turned on), gh, kubectl, AWS CLI v2, Puppet Master
- ripgrep, jq, curl, and other basic tools

Downloads are checked against a signature or checksum where the publisher offers one.
The AWS CLI signing key is committed here as `aws-cli.asc`. It expires on 2027-07-01;
after that, get the new key from the
[AWS CLI install docs](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html).

## Build

The image's git identity comes from build args, so it isn't stored in this repo:

```sh
container build \
  --build-arg GIT_NAME="Your Name" \
  --build-arg GIT_EMAIL="you@example.com" \
  --build-arg GIT_SIGNINGKEY="<gpg key id>" \
  -t claude-code .
```

`docker build` takes the same arguments. Optional args pin tool versions: `KUBECTL_VERSION`,
`GH_VERSION`, `PM_VERSION`, `AWS_VERSION` and `CLAUDE_VERSION`. Leave out `CLAUDE_VERSION`
to get the latest Claude Code.

## Run

Mount a host folder as the container's home, so logins and settings are kept between runs,
and mount your project at `/work`:

```sh
container run -it --rm \
  -v ~/.claude-container:/home/dev \
  -v "$PWD":/work \
  claude-code
```

Keep that home folder separate from this repo. The agent inside the container can write to
anything mounted, so a mounted home must not contain files your host runs (build scripts,
`.git/hooks`) or files the image trusts (`Dockerfile`, `aws-cli.asc`).

## License

[MIT](LICENSE)
