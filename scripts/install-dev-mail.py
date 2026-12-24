#!/usr/bin/env python3
"""Verify SMTP over STARTTLS and install a private environment file on dev."""
import getpass
import re
import shlex
import subprocess
import sys

VERIFY = """
const mail = require('nodemailer');
const {SMTP_HOST:host, SMTP_PORT:port, SMTP_USER:user, SMTP_PASSWORD:pass} = process.env;
const smtp = mail.createTransport({
  host, port: Number(port), secure: false, requireTLS: true, auth: {user, pass},
  connectionTimeout: 10000, greetingTimeout: 10000, socketTimeout: 15000
});
smtp.verify().then(() => console.log('SMTP authentication verified.')).catch(e => {
  console.error('SMTP verification failed', e.code, e.responseCode || '');
  process.exitCode = 1;
}).finally(() => smtp.close());
"""

INSTALL = """
set -eu
umask 077
test "$(hostname)" = beanledger
dir=/etc/beanledger
install -d -m 700 "$dir"
tmp=$(mktemp "$dir/.mail.XXXXXX")
trap 'rm -f "$tmp"' EXIT
cat > "$tmp"
app=$(systemctl show -p WorkingDirectory --value beanledger)
node=$(readlink -f "/proc/$(systemctl show -p MainPID --value beanledger)/exe")
systemd-run --quiet --wait --pipe -p User=beanledger -p WorkingDirectory="$app" \\
  -p EnvironmentFile="$tmp" "$node" -e "$1" </dev/null
if test -f "$dir/mail.env"; then
  cp -p "$dir/mail.env" "$dir/mail.env.previous"
fi
mv -f "$tmp" "$dir/mail.env"
echo 'Installed /etc/beanledger/mail.env. The running service is unchanged.'
"""


def render(sender, username, password):
    if not re.fullmatch(r'[A-Za-z0-9_.+-]+@[A-Za-z0-9.-]+', sender):
        raise ValueError('Enter a sender email address without a display name.')
    settings = dict(MAIL_TRANSPORT='smtp', MAIL_FROM=f'BeanLedger <{sender}>',
                    SMTP_HOST='mail.smtp2go.com', SMTP_PORT='2525',
                    SMTP_USER=username, SMTP_PASSWORD=password)
    lines = []
    for key, value in settings.items():
        if not value or not value.isprintable():
            raise ValueError(f'Invalid {key}')
        escaped = value.replace('\\', '\\\\').replace('"', '\\"')
        lines.append(f'{key}="{escaped}"')
    return '\n'.join(lines) + '\n'


def install(contents):
    remote = shlex.join(['sudo', '-n', 'bash', '-c', INSTALL, 'install-mail', VERIFY])
    subprocess.run(['ssh', '-T', '-o', 'BatchMode=yes', 'beanledger-dev', remote],
                   input=contents, text=True, check=True)


if __name__ == '__main__':
    if not sys.stdin.isatty():
        sys.exit('Run from an interactive terminal.')
    sender = input('Verified sender address: ').strip()
    username = input('SMTP2GO SMTP username: ').strip()
    password = getpass.getpass('SMTP2GO SMTP password: ')
    install(render(sender, username, password))
