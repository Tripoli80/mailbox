#!/usr/bin/env python3
"""Send one message from the first test mailbox.  usage: send-test.py CREDENTIALS_FILE RECIPIENT SUBJECT"""
import email.utils, re, smtplib, ssl, sys

creds = sorted(re.findall(r"^(\S+@\S+) password: (\S+)$", open(sys.argv[1]).read(), re.M))
user, password = creds[0]
to, subject = sys.argv[2], sys.argv[3]
msg = (f"From: Test One <{user}>\r\nTo: {to}\r\nSubject: {subject}\r\nDate: {email.utils.formatdate()}\r\n"
       f"Message-ID: {email.utils.make_msgid(domain=user.split('@')[1])}\r\n"
       "MIME-Version: 1.0\r\nContent-Type: text/plain; charset=utf-8\r\n\r\n"
       "Hello,\r\n\r\nThis message checks delivery from the new example.com mail server. "
       "Please ignore it.\r\n\r\nBest regards,\r\nTest One\r\n")
with smtplib.SMTP_SSL("mail.example.com", 465, context=ssl.create_default_context(), timeout=30) as s:
    s.login(user, password)
    s.sendmail(user, [to], msg)
print("sent", user, "->", to)
