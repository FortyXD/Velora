"""Install and restore desktop integration for login screens and KDE applications."""


def desktop_quote(value):
    """Escape a literal argument for the Exec field of a desktop entry."""
    value = str(value)
    for character in ("\\", '"', "`", "$"):
        value = value.replace(character, "\\" + character)
    return '"' + value.replace("\\", "\\\\").replace("%", "%%") + '"'
