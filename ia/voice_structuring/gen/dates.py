"""Relative dates as they are said, and the date they stand for given the recording time."""

import datetime as dt

from .numbers import words

FR_DAYS = ["lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi", "dimanche"]
EN_DAYS = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
FR_MONTHS = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août",
             "septembre", "octobre", "novembre", "décembre"]
EN_MONTHS = ["January", "February", "March", "April", "May", "June", "July", "August",
             "September", "October", "November", "December"]

# Said without a date that can be resolved: the words stay in the text, no @date.
VAGUE = {
    "fr": ["la semaine prochaine", "un de ces jours", "avant la fin du mois", "bientôt", "dès que possible",
           "quand j'aurai le temps", "ce week-end", "avant les vacances"],
    "en": ["next week", "one of these days", "before the end of the month", "soon", "when I have time",
           "this weekend", "before the holidays"],
}


def en_ordinal(n):
    suffix = "th" if 11 <= n % 100 <= 13 else {1: "st", 2: "nd", 3: "rd"}.get(n % 10, "th")
    return f"{n}{suffix}"


def spoken_time(rng, lang):
    """A time of day as Whisper might write it, and its HH:MM value."""
    hour = rng.choice([8, 9, 9, 10, 10, 11, 12, 14, 14, 15, 16, 17, 18, 18, 19, 20])
    minute = rng.choice([0, 0, 0, 0, 30, 30, 15, 45])
    value = f"{hour:02d}:{minute:02d}"
    if lang == "en":
        h12 = hour - 12 if hour > 12 else hour
        suffix = "pm" if hour >= 12 else "am"
        forms = [f"at {h12}:{minute:02d} {suffix}" if minute else f"at {h12} {suffix}"]
        if minute == 0:
            forms.append(f"at {h12} o'clock")
        return rng.choice(forms), value
    forms = []
    if minute == 0:
        forms += [f"à {hour} heures", f"à {hour}h", f"à {hour} h", f"à {words(hour, 'fr')} heures"]
    else:
        forms += [f"à {hour}h{minute:02d}", f"à {hour} h {minute:02d}", f"à {hour} heures {minute}"]
        if minute == 30:
            forms.append(f"à {hour} heures et demie")
    if hour == 12 and minute == 0:
        forms.append("à midi")
    return rng.choice(forms).replace("1 heures", "1 heure").replace("un heures", "une heure"), value


KINDS = {"tomorrow": 18, "after": 5, "today": 6, "weekday": 22, "next_weekday": 7, "day": 8, "day_month": 8,
         "in_days": 8, "vague": 18}


def resolve(rng, recorded, lang, allow_time=True, kinds=None):
    """A said date: (phrase, date or None, time or None). Never the weekday of the recording itself."""
    today = recorded.date()
    names = kinds or list(KINDS)
    kind = rng.choices(names, weights=[KINDS[k] for k in names])[0]
    days, months = (FR_DAYS, FR_MONTHS) if lang == "fr" else (EN_DAYS, EN_MONTHS)
    if kind == "vague":
        return rng.choice(VAGUE[lang]), None, None
    if kind == "tomorrow":
        date, phrase = today + dt.timedelta(days=1), "demain" if lang == "fr" else "tomorrow"
    elif kind == "after":
        date, phrase = today + dt.timedelta(days=2), "après-demain" if lang == "fr" else "the day after tomorrow"
    elif kind == "today":
        date = today
        phrase = rng.choice(["aujourd'hui", "ce soir"]) if lang == "fr" else rng.choice(["today", "tonight"])
    elif kind in ("weekday", "next_weekday"):
        ahead = rng.randint(1, 6)
        date = today + dt.timedelta(days=ahead)
        name = days[date.weekday()]
        # « mardi prochain » is only clear when that day has already passed this week.
        if kind == "next_weekday" and date.weekday() <= today.weekday():
            phrase = f"{name} prochain" if lang == "fr" else f"next {name}"
        else:
            phrase = name if lang == "fr" else f"on {name}"
    elif kind == "day":
        day = rng.randint(1, 28)
        if day == today.day:
            day = day % 28 + 1
        year, month = today.year, today.month
        if day < today.day:
            year, month = (year + 1, 1) if month == 12 else (year, month + 1)
        date = dt.date(year, month, day)
        phrase = f"le {day}" if lang == "fr" else f"on the {en_ordinal(day)}"
    elif kind == "day_month":
        date = today + dt.timedelta(days=rng.randint(3, 120))
        phrase = (f"le {date.day if date.day > 1 else '1er'} {months[date.month - 1]}" if lang == "fr"
                  else f"on {months[date.month - 1]} {date.day}")
    else:
        n = rng.randint(2, 10)
        date = today + dt.timedelta(days=n)
        number = words(n, lang) if rng.random() < 0.5 else str(n)
        phrase = f"dans {number} jours" if lang == "fr" else f"in {number} days"
    time = None
    if allow_time and kind != "vague" and rng.random() < 0.25:
        said, time = spoken_time(rng, lang)
        if phrase == "ce soir" and int(time[:2]) < 18:
            phrase = "aujourd'hui"
        if phrase == "tonight" and int(time[:2]) < 18:
            phrase = "today"
        phrase = f"{phrase} {said}"
    return phrase, date, time


def written(date, lang):
    """The date written in full in a text: « vendredi 11 décembre », « Friday, December 11 »."""
    if lang == "fr":
        day = "1er" if date.day == 1 else str(date.day)
        return f"{FR_DAYS[date.weekday()]} {day} {FR_MONTHS[date.month - 1]}"
    return f"{EN_DAYS[date.weekday()]}, {EN_MONTHS[date.month - 1]} {date.day}"


def past(rng, recorded, lang):
    """A past day said relatively: (phrase, date)."""
    today = recorded.date()
    kind = rng.choice(["yesterday", "weekday", "before"])
    if kind == "yesterday":
        return ("hier" if lang == "fr" else "yesterday"), today - dt.timedelta(days=1)
    if kind == "before":
        return ("avant-hier" if lang == "fr" else "the day before yesterday"), today - dt.timedelta(days=2)
    back = rng.randint(2, 6)
    date = today - dt.timedelta(days=back)
    name = (FR_DAYS if lang == "fr" else EN_DAYS)[date.weekday()]
    return (f"{name} dernier" if lang == "fr" else f"last {name}"), date


def month_ahead(rng, recorded, lang):
    """« en janvier »: (phrase, 'YYYY-MM'), always a month after the recording's."""
    ahead = rng.randint(1, 5)
    month = (recorded.month - 1 + ahead) % 12 + 1
    year = recorded.year + (recorded.month - 1 + ahead) // 12
    name = (FR_MONTHS if lang == "fr" else EN_MONTHS)[month - 1]
    return (f"en {name}" if lang == "fr" else f"in {name}"), f"{year}-{month:02d}"
