// ---
// Copyright 2026 The laravel-d authors
// SPDX-License-Identifier: MIT
// ---

/// Request validation with Laravel's rule strings, such as `"required|email|max:255"`.
///
/// Rules are parsed when a request is validated, not when the program is compiled.
/// That keeps compile times low and lets rules come from anywhere.
module laravel.validation;

import std.conv;
import std.json;
import laravel.http;
import laravel.internal;

/// The errors of a failed validation. The keys are field names and the values are messages.
alias ErrorBag = string[][string];

/// Thrown when the input does not follow the rules. The application answers with 422 and the errors for JSON clients,
/// and with a redirect back with the errors in the session for everyone else.
class ValidationException : HttpException {
    ErrorBag errors;

    this(ErrorBag errors, string file = __FILE__, size_t line = __LINE__) {
        super(422, summarize(errors), file, line);
        this.errors = errors;
    }
}

/// The validated input. It only has the fields that had rules.
struct Validated {
    JSONValue data;

    /// Returns a value as text, or the fallback if it is missing or null.
    string get(string name, string fallback = "") {
        if (auto value = name in data.object) return asText(*value, fallback);
        return fallback;
    }

    /// Returns a value as an integer, or the fallback.
    long getInt(string name, long fallback = 0) {
        auto text = get(name);
        try return text.length ? text.to!long : fallback;
        catch (ConvException) return fallback;
    }

    /// Returns a value as a boolean, or the fallback.
    bool getBool(string name, bool fallback = false) {
        auto text = get(name).toLowerAscii;
        if (text.length == 0) return fallback;
        return text == "true" || text == "1" || text == "on" || text == "yes";
    }

    /// Returns true if the field was validated and has a value.
    bool has(string name) {
        auto value = name in data.object;
        return value !is null && value.type != JSONType.null_;
    }
}

/// Validates the body and query string of the request. Throws `ValidationException` if a rule fails.
/// Example: `auto data = request.validate(["email": "required|email", "age": "nullable|integer|min:18"]);`
Validated validate(Request request, string[string] rules, string[string] messages = null) {
    return validateInput(request.all(), rules, messages);
}

/// Validates a JSON object. Throws `ValidationException` if a rule fails.
Validated validateInput(JSONValue input, string[string] rules, string[string] messages = null) {
    auto errors = checkInput(input, rules, messages);
    if (errors.length) throw new ValidationException(errors);
    Validated result;
    result.data = JSONValue(string[string].init);
    foreach (field; rules.byKey) {
        if (auto value = field in input.object) result.data[field] = *value;
    }
    return result;
}

/// Checks a JSON object against the rules and returns the errors without throwing.
/// Custom messages are keyed by `rule` or `field.rule`, for example `"email.required"`.
ErrorBag checkInput(JSONValue input, string[string] rules, string[string] messages = null) {
    ErrorBag errors;
    if (input.type != JSONType.object) input = JSONValue(string[string].init);
    foreach (field, ruleText; rules) {
        auto list = parseRules(ruleText);
        auto value = field in input.object;
        auto isMissing = value is null || isBlank(*value);

        // A blank field only matters if it must be there. Otherwise the other rules are skipped,
        // which is what `nullable` and `sometimes` mean in Laravel.
        if (isMissing) {
            if (hasRule(list, "required")) addError(errors, field, "required", list, messages);
            else if (hasRule(list, "accepted")) addError(errors, field, "accepted", list, messages);
            continue;
        }
        foreach (rule; list) {
            if (rule.name == "required" || rule.name == "nullable") continue;
            if (!passes(rule, field, *value, input, list)) addError(errors, field, rule.name, list, messages, rule);
        }
    }
    return errors;
}

// --- Rules

private struct Rule {
    string name;
    string[] params;
}

private Rule[] parseRules(string text) {
    Rule[] result;
    foreach (part; text.splitBy('|')) {
        auto item = part.trim;
        if (item.length == 0) continue;
        auto colon = item.indexOf(':');
        if (colon < 0) {
            result ~= Rule(item, []);
        } else {
            result ~= Rule(item[0 .. colon], item[colon + 1 .. $].splitBy(','));
        }
    }
    return result;
}

private bool hasRule(Rule[] list, string name) {
    foreach (rule; list) {
        if (rule.name == name) return true;
    }
    return false;
}

private bool isBlank(JSONValue value) {
    switch (value.type) {
        case JSONType.null_: return true;
        case JSONType.string: return value.str.trim.length == 0;
        case JSONType.array: return value.array.length == 0;
        default: return false;
    }
}

/// Returns the value as text. Numbers and booleans are written the way JSON writes them.
private string asText(JSONValue value, string fallback = "") {
    switch (value.type) {
        case JSONType.string: return value.str;
        case JSONType.null_: return fallback;
        default: return value.toString;
    }
}

private bool isIntegerText(string text) {
    auto digits = text.length && (text[0] == '-' || text[0] == '+') ? text[1 .. $] : text;
    if (digits.length == 0) return false;
    foreach (c; digits) {
        if (c < '0' || c > '9') return false;
    }
    return true;
}

private bool isNumericText(string text) {
    if (text.length == 0) return false;
    try {
        text.to!double;
        // `to!double` accepts "nan", "inf" and hex floats. Forms never mean those.
        foreach (c; text) {
            if (!((c >= '0' && c <= '9') || c == '.' || c == '-' || c == '+' || c == 'e' || c == 'E')) return false;
        }
        return true;
    } catch (ConvException) {
        return false;
    }
}

private bool isNumeric(JSONValue value) {
    switch (value.type) {
        case JSONType.integer, JSONType.uinteger, JSONType.float_: return true;
        case JSONType.string: return isNumericText(value.str.trim);
        default: return false;
    }
}

/// The size of a value for `min`, `max` and `between`: the number itself for numeric rules, otherwise the length.
private double sizeOf(JSONValue value, Rule[] list) {
    if ((hasRule(list, "integer") || hasRule(list, "numeric")) && isNumeric(value)) {
        return asText(value).trim.to!double;
    }
    if (value.type == JSONType.array) return value.array.length;
    return characterCount(asText(value));
}

/// Counts characters, not bytes, so "é" is one.
private size_t characterCount(string text) {
    size_t count = 0;
    foreach (c; text) {
        if ((c & 0xC0) != 0x80) count += 1;
    }
    return count;
}

private bool isAsciiLetter(char c) { return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'); }
private bool isAsciiDigit(char c) { return c >= '0' && c <= '9'; }

private bool allChars(string text, bool function(char) test) {
    foreach (c; text) {
        if (!test(c)) return false;
    }
    return true;
}

/// A simple address check: one `@`, a local part, and a domain with dots and no empty parts.
bool isEmail(string text) {
    if (text.length < 3 || text.length > 254) return false;
    auto at = text.indexOf('@');
    if (at <= 0) return false;
    auto local = text[0 .. at];
    auto domain = text[at + 1 .. $];
    if (domain.indexOf('@') >= 0 || local.length > 64 || domain.indexOf('.') < 0) return false;
    foreach (c; text) {
        if (c <= ' ' || c >= 127 || c == ',' || c == ';' || c == '<' || c == '>' || c == '(' || c == ')') return false;
    }
    foreach (label; domain.splitBy('.')) {
        if (label.length == 0 || label[0] == '-' || label[$ - 1] == '-') return false;
    }
    return true;
}

private bool isUrl(string text) {
    auto rest = text.hasPrefix("https://") ? text[8 .. $] : text.hasPrefix("http://") ? text[7 .. $] : null;
    if (rest.length == 0) return false;
    foreach (c; text) {
        if (c <= ' ' || c >= 127) return false;
    }
    return rest[0] != '/' && rest[0] != '?' && rest[0] != '#';
}

private bool passes(Rule rule, string field, JSONValue value, JSONValue input, Rule[] list) {
    auto text = asText(value);
    switch (rule.name) {
        case "string":
            return value.type == JSONType.string;
        case "integer":
            return value.type == JSONType.integer || value.type == JSONType.uinteger
                || (value.type == JSONType.string && isIntegerText(value.str.trim));
        case "numeric":
            return isNumeric(value);
        case "boolean":
            if (value.type == JSONType.true_ || value.type == JSONType.false_) return true;
            auto lower = text.toLowerAscii;
            return lower == "true" || lower == "false" || lower == "1" || lower == "0";
        case "accepted":
            if (value.type == JSONType.true_) return true;
            auto lower = text.toLowerAscii;
            return lower == "yes" || lower == "on" || lower == "1" || lower == "true";
        case "email":
            return value.type == JSONType.string && isEmail(text.trim);
        case "url":
            return value.type == JSONType.string && isUrl(text);
        case "alpha":
            return text.length > 0 && allChars(text, &isAsciiLetter);
        case "alpha_num":
            return text.length > 0 && allChars(text, (char c) => isAsciiLetter(c) || isAsciiDigit(c));
        case "alpha_dash":
            return text.length > 0 && allChars(text, (char c) => isAsciiLetter(c) || isAsciiDigit(c) || c == '-' || c == '_');
        case "min":
            return sizeOf(value, list) >= param(rule, 0);
        case "max":
            return sizeOf(value, list) <= param(rule, 0);
        case "between":
            auto size = sizeOf(value, list);
            return size >= param(rule, 0) && size <= param(rule, 1);
        case "in":
            return contains(rule.params, text);
        case "not_in":
            return !contains(rule.params, text);
        case "same":
            return fieldText(input, rule.params.length ? rule.params[0] : "") == text;
        case "confirmed":
            return fieldText(input, field ~ "_confirmation") == text;
        default:
            throw new Exception("Unknown validation rule [" ~ rule.name ~ "] for the field [" ~ field ~ "].");
    }
}

private double param(Rule rule, size_t index) {
    if (index >= rule.params.length) {
        throw new Exception("The validation rule [" ~ rule.name ~ "] needs more parameters.");
    }
    try return rule.params[index].trim.to!double;
    catch (ConvException) throw new Exception("The validation rule [" ~ rule.name ~ "] needs a number, got [" ~ rule.params[index] ~ "].");
}

private bool contains(string[] items, string item) {
    foreach (candidate; items) {
        if (candidate == item) return true;
    }
    return false;
}

private string fieldText(JSONValue input, string name) {
    if (auto value = name in input.object) return asText(*value);
    return "";
}

// --- Messages

private immutable defaultMessages = [
    "required": "The :attribute field is required.",
    "accepted": "The :attribute field must be accepted.",
    "string": "The :attribute field must be a string.",
    "integer": "The :attribute field must be an integer.",
    "numeric": "The :attribute field must be a number.",
    "boolean": "The :attribute field must be true or false.",
    "email": "The :attribute field must be a valid email address.",
    "url": "The :attribute field must be a valid URL.",
    "alpha": "The :attribute field must only contain letters.",
    "alpha_num": "The :attribute field must only contain letters and numbers.",
    "alpha_dash": "The :attribute field must only contain letters, numbers, dashes and underscores.",
    "in": "The selected :attribute is invalid.",
    "not_in": "The selected :attribute is invalid.",
    "same": "The :attribute field must match :other.",
    "confirmed": "The :attribute field confirmation does not match.",
];

private void addError(ref ErrorBag errors, string field, string ruleName, Rule[] list, string[string] messages, Rule rule = Rule.init) {
    auto message = findMessage(field, ruleName, list, messages);
    message = message.replaceText(":attribute", field.replaceText("_", " "));
    if (rule.params.length > 0) {
        message = message.replaceText(":min", rule.params[0]).replaceText(":max", rule.params[$ - 1]);
        message = message.replaceText(":other", rule.params[0]);
        string values;
        foreach (i, item; rule.params) values ~= (i ? ", " : "") ~ item;
        message = message.replaceText(":values", values);
    }
    errors[field] ~= message;
}

private string findMessage(string field, string ruleName, Rule[] list, string[string] messages) {
    if (auto custom = (field ~ "." ~ ruleName) in messages) return *custom;
    if (auto custom = ruleName in messages) return *custom;
    switch (ruleName) {
        case "min", "max", "between":
            // These depend on the type of the field: a number, an array or text.
            auto isNumber = hasRule(list, "integer") || hasRule(list, "numeric");
            auto unit = isNumber ? "" : " characters";
            if (ruleName == "min") return "The :attribute field must be at least :min" ~ unit ~ ".";
            if (ruleName == "max") return "The :attribute field must not be greater than :max" ~ unit ~ ".";
            return "The :attribute field must be between :min and :max" ~ unit ~ ".";
        default:
            if (auto message = ruleName in defaultMessages) return *message;
            return "The :attribute field is invalid.";
    }
}

/// Builds the message of a failed validation, like Laravel: the first message and a count of the others.
/// The first message belongs to the field that comes first alphabetically, so the text is always the same.
string summarize(ErrorBag errors) {
    size_t count = 0;
    string firstField;
    foreach (field, messages; errors) {
        count += messages.length;
        if (firstField.length == 0 || field < firstField) firstField = field;
    }
    if (count == 0) return "The given data was invalid.";
    auto first = errors[firstField][0];
    if (count == 1) return first;
    return first ~ " (and " ~ (count - 1).to!string ~ " more " ~ (count == 2 ? "error" : "errors") ~ ")";
}

// --- Tests

private JSONValue obj(string text) { return parseJSON(text); }

// Required, blank values and skipped rules.
unittest {
    auto errors = checkInput(obj(`{"name": "  ", "age": "x"}`), ["name": "required|string", "email": "required|email", "nick": "string|max:3", "age": "nullable|integer"]);
    assert(errors["name"] == ["The name field is required."]);
    assert(errors["email"] == ["The email field is required."]);
    assert(("nick" in errors) is null);              // Missing and not required: skipped.
    assert(errors["age"] == ["The age field must be an integer."]);
}

// Types and the numeric rules.
unittest {
    assert(checkInput(obj(`{"a": 5, "b": "5", "c": "5.5", "d": true, "e": "x"}`), [
        "a": "integer|min:5|max:5", "b": "integer", "c": "numeric", "d": "boolean", "e": "string"]).length == 0);
    auto errors = checkInput(obj(`{"a": 4, "b": "5.5", "c": "nan", "d": "maybe", "e": 7}`), [
        "a": "integer|min:5", "b": "integer", "c": "numeric", "d": "boolean", "e": "string"]);
    assert(errors["a"] == ["The a field must be at least 5."]);
    assert(errors.length == 5);
}

// Sizes: text counts characters, numbers compare their value.
unittest {
    auto ok = checkInput(obj(`{"name": "éé", "n": "10"}`), ["name": "min:2|max:2", "n": "integer|between:1,10"]);
    assert(ok.length == 0);
    auto bad = checkInput(obj(`{"name": "abcd", "n": "11"}`), ["name": "max:3", "n": "integer|between:1,10"]);
    assert(bad["name"] == ["The name field must not be greater than 3 characters."]);
    assert(bad["n"] == ["The n field must be between 1 and 10."]);
}

// Email, URL and character rules.
unittest {
    foreach (good; ["a@b.co", "first.last+tag@example.com"]) assert(isEmail(good), good);
    foreach (bad; ["", "a", "a@b", "@b.co", "a@@b.co", "a b@c.co", "a@b..co", "a@-b.co", "a@b.co,c@d.co"]) assert(!isEmail(bad), bad);
    assert(checkInput(obj(`{"u": "https://example.com/x?y=1", "a": "abc", "d": "a-b_1"}`), ["u": "url", "a": "alpha", "d": "alpha_dash"]).length == 0);
    assert(checkInput(obj(`{"u": "ftp://x", "v": "https://", "a": "ab1"}`), ["u": "url", "v": "url", "a": "alpha"]).length == 3);
}

// Choices and comparisons.
unittest {
    assert(checkInput(obj(`{"role": "admin", "password": "s3", "password_confirmation": "s3", "a": "x", "b": "x"}`), [
        "role": "in:admin,editor", "password": "confirmed", "b": "same:a"]).length == 0);
    auto errors = checkInput(obj(`{"role": "root", "password": "s3", "password_confirmation": "no", "terms": "off"}`), [
        "role": "in:admin,editor|not_in:root", "password": "confirmed", "terms": "accepted"]);
    assert(errors["role"].length == 2 && errors["password"].length == 1 && errors["terms"] == ["The terms field must be accepted."]);
}

// Custom messages, attribute names and the summary.
unittest {
    auto errors = checkInput(obj(`{}`), ["first_name": "required", "email": "required"], ["required": "Fill in :attribute.", "email.required": "We need your email."]);
    assert(errors["first_name"] == ["Fill in first name."] && errors["email"] == ["We need your email."]);
    assert(summarize(errors) == "We need your email. (and 1 more error)");
    assert(summarize(["a": ["x"]]) == "x");
}

// Validation returns only the fields that have rules, and bad rules are programming errors.
unittest {
    auto data = validateInput(obj(`{"name": "Ada", "age": "36", "extra": 1, "ok": "yes"}`), ["name": "required", "age": "integer", "ok": "accepted"]);
    assert(data.get("name") == "Ada" && data.getInt("age") == 36 && data.getBool("ok") && !data.has("extra"));
    try {
        validateInput(obj(`{}`), ["name": "required"]);
        assert(0);
    } catch (ValidationException e) {
        assert(e.status == 422 && e.errors["name"].length == 1);
    }
    try {
        checkInput(obj(`{"a": 1}`), ["a": "madeup"]);
        assert(0);
    } catch (Exception e) {
        assert(e.msg == "Unknown validation rule [madeup] for the field [a].");
    }
}
