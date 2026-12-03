import re


def normalize_phone(value):
    if not isinstance(value, str) or len(value) > 40 or not re.fullmatch(r'[+0-9\s().-]+', value):
        return None
    digits = re.sub(r'[^0-9]', '', value)
    if digits.startswith('00'):
        digits = digits[2:]
    return digits if 6 <= len(digits) <= 15 else None


def mask_phone(value):
    digits = normalize_phone(value)
    return digits[:2] + '*' * (len(digits) - 4) + digits[-2:] if digits else None
