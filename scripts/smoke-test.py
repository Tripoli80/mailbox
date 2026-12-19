#!/usr/bin/env python3
"""End-to-end checks from outside the server.  usage: smoke-test.py deploy/mailbox-credentials.txt [host]
Sends one message test1 -> test2 and checks TLS, delivery, DKIM, relay and isolation rules."""
import email, imaplib, poplib, re, smtplib, socket, ssl, sys, time, urllib.request, uuid

HOST = sys.argv[2] if len(sys.argv) > 2 else "mail.example.com"
creds = dict(re.findall(r"^(\S+@\S+) password: (\S+)$", open(sys.argv[1]).read(), re.M))
(u1, p1), (u2, p2) = sorted(creds.items())[:2]
CTX = ssl.create_default_context()  # verifies chain and host name
failed = 0


def check(name, fn):
    global failed
    try:
        detail = fn()
        print(f"PASS {name}" + (f" — {detail}" if detail else ""))
    except Exception as e:
        failed += 1
        print(f"FAIL {name} — {type(e).__name__}: {e}")


def submission(port):
    if port == 465:
        return smtplib.SMTP_SSL(HOST, port, context=CTX, timeout=30)
    s = smtplib.SMTP(HOST, port, timeout=30)
    s.starttls(context=CTX)
    return s


def send(port, subject):
    with submission(port) as s:
        s.login(u1, p1)
        s.sendmail(u1, [u2], f"From: {u1}\r\nTo: {u2}\r\nSubject: {subject}\r\n"
                   f"Date: {email.utils.formatdate()}\r\nMessage-ID: {email.utils.make_msgid(domain='example.com')}\r\n\r\n"
                   "Smoke test message.\r\n")


def delivery(port):
    subject = f"smoke {uuid.uuid4().hex[:10]}"
    send(port, subject)
    with imaplib.IMAP4_SSL(HOST, 993, ssl_context=CTX, timeout=30) as m:
        m.login(u2, p2)
        for _ in range(30):
            for box in ("INBOX", '"Junk Mail"'):
                if m.select(box)[0] != "OK":
                    continue
                ids = m.search(None, "SUBJECT", f'"{subject}"')[1][0].split()
                if ids:
                    raw = m.fetch(ids[-1], "(RFC822)")[1][0][1]
                    msg = email.message_from_bytes(raw)
                    assert msg["DKIM-Signature"], "no DKIM signature"
                    assert box == "INBOX", "delivered to junk"
                    return "INBOX, DKIM-signed"
            time.sleep(1)
    raise AssertionError("not delivered within 30 s")


def refused(fn):
    try:
        code = fn()
    except (smtplib.SMTPException, imaplib.IMAP4.error) as e:
        return str(e)[:90]
    assert code is not None and code >= 500, f"was accepted (code {code})"
    return f"code {code}"


def relay():
    with smtplib.SMTP(HOST, 25, timeout=30) as s:
        s.starttls(context=CTX)
        s.ehlo()
        assert not s.has_extn("auth"), "AUTH offered on port 25"
        s.mail("someone@example.net")
        return s.rcpt("victim@example.org")[0]


def spoof():
    with submission(465) as s:
        s.login(u1, p1)
        code = s.mail(u2)[0]
        return code if code >= 500 else s.rcpt(u2)[0]


def foreign_login():
    with imaplib.IMAP4_SSL(HOST, 993, ssl_context=CTX, timeout=30) as m:
        m.login(u2, p1)


def plain_mail():
    with smtplib.SMTP(HOST, 25, timeout=30) as s:
        s.ehlo()
        return s.mail("someone@example.net")[0]


def closed_ports():
    for port in (587, 4190):
        try:
            socket.create_connection((HOST, port), 5).close()
        except OSError:
            continue
        raise AssertionError(f"port {port} is open")


def pop3():
    p = poplib.POP3_SSL(HOST, 995, context=CTX, timeout=30)
    p.user(u2)
    p.pass_(p2)
    count = p.stat()[0]
    p.quit()
    return f"{count} messages"


def web(path, host=HOST):
    with urllib.request.urlopen(f"https://{host}{path}", context=CTX, timeout=30) as r:
        return f"HTTP {r.status}"


check("submission 465 -> IMAP", lambda: delivery(465))
check("no open relay on 25", lambda: refused(relay))
check("user cannot send as another user", lambda: refused(spoof))
check("user password does not open another mailbox", lambda: refused(foreign_login))
check("no unencrypted mail on 25", lambda: refused(plain_mail))
check("ports 587 and 4190 closed", closed_ports)
check("POP3S 995", pop3)
check("webmail", lambda: web("/webmail/"))
check("admin", lambda: web("/admin"))
check("autoconfig", lambda: web(f"/mail/config-v1.1.xml?emailaddress={u1}", "autoconfig.example.com"))
check("MTA-STS policy", lambda: web("/.well-known/mta-sts.txt", "mta-sts.example.com"))
sys.exit(1 if failed else 0)
