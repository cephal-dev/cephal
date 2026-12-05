"""Numbers written in words, the way Whisper sometimes writes them (French and English)."""

FR_UNITS = ["zéro", "un", "deux", "trois", "quatre", "cinq", "six", "sept", "huit", "neuf", "dix",
            "onze", "douze", "treize", "quatorze", "quinze", "seize", "dix-sept", "dix-huit", "dix-neuf"]
FR_TENS = {20: "vingt", 30: "trente", 40: "quarante", 50: "cinquante", 60: "soixante"}

EN_UNITS = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
            "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen"]
EN_TENS = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]


def _fr_below_100(n):
    if n < 20:
        return FR_UNITS[n]
    if n < 70:
        tens, unit = n - n % 10, n % 10
        if unit == 0:
            return FR_TENS[tens]
        return f"{FR_TENS[tens]} et un" if unit == 1 else f"{FR_TENS[tens]}-{FR_UNITS[unit]}"
    if n < 80:
        return "soixante et onze" if n == 71 else f"soixante-{FR_UNITS[n - 60]}"
    if n == 80:
        return "quatre-vingts"
    return f"quatre-vingt-{FR_UNITS[n - 80]}"


def _fr_below_1000(n):
    if n < 100:
        return _fr_below_100(n)
    hundreds, rest = divmod(n, 100)
    head = "cent" if hundreds == 1 else f"{FR_UNITS[hundreds]} cent"
    if rest == 0:
        return head + ("s" if hundreds > 1 else "")
    return f"{head} {_fr_below_100(rest)}"


def fr_words(n):
    """French words for 0 <= n < 1 000 000."""
    if n < 1000:
        return _fr_below_1000(n)
    thousands, rest = divmod(n, 1000)
    head = "mille" if thousands == 1 else f"{_fr_below_1000(thousands)} mille"
    return head if rest == 0 else f"{head} {_fr_below_1000(rest)}"


def _en_below_1000(n):
    if n < 20:
        return EN_UNITS[n]
    if n < 100:
        tens, unit = divmod(n, 10)
        return EN_TENS[tens] + (f"-{EN_UNITS[unit]}" if unit else "")
    hundreds, rest = divmod(n, 100)
    head = f"{EN_UNITS[hundreds]} hundred"
    return head if rest == 0 else f"{head} {_en_below_1000(rest)}"


def en_words(n):
    if n < 1000:
        return _en_below_1000(n)
    thousands, rest = divmod(n, 1000)
    head = f"{_en_below_1000(thousands)} thousand"
    return head if rest == 0 else f"{head} {_en_below_1000(rest)}"


def words(n, lang):
    return fr_words(n) if lang == "fr" else en_words(n)


if __name__ == "__main__":
    for n in (0, 1, 21, 71, 80, 81, 91, 99, 100, 200, 201, 325, 1000, 2026, 15000):
        print(n, fr_words(n), "|", en_words(n))
