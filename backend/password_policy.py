"""Rules for newly chosen passwords; legacy credentials may still sign in."""
import re


def valid_password(value):
    return (isinstance(value,str) and 12 <= len(value) <= 256
            and all(re.search(pattern,value) for pattern in
                    (r'[A-Z]',r'[a-z]',r'[0-9]',r'[^a-zA-Z0-9\s]')))
