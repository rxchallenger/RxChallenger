#!/usr/bin/env python3
"""
Extract drug data from drugs_script.gd and save as JSON files.
"""

import re
import json
import os

def extract_dictionary(content, dict_name):
    """Extract a GDScript dictionary from the file content."""
    # Find the dictionary declaration
    pattern = rf'{dict_name}\s*:\s*Dictionary\s*=\s*\{{'
    match = re.search(pattern, content)
    if not match:
        return None

    start = match.end() - 1  # Start at the opening brace
    brace_count = 0
    i = start
    in_string = False
    string_delimiter = None
    escaped = False

    while i < len(content):
        char = content[i]

        if not escaped and char in ('"', "'") and (not in_string or char == string_delimiter):
            if not in_string:
                in_string = True
                string_delimiter = char
            else:
                in_string = False
                string_delimiter = None
        elif not escaped and char == '\\' and in_string:
            escaped = True
            i += 1
            continue

        if not in_string:
            if char == '{':
                brace_count += 1
            elif char == '}':
                brace_count -= 1
                if brace_count == 0:
                    break

        escaped = False
        i += 1

    dict_text = content[start:i+1]
    return parse_gdscript_dict(dict_text)

def parse_gdscript_dict(text):
    """Parse a GDScript dictionary text into a Python dict."""
    # Remove outer braces
    text = text.strip()
    if text.startswith('{'):
        text = text[1:]
    if text.endswith('}'):
        text = text[:-1]

    result = {}
    i = 0
    n = len(text)

    while i < n:
        # Skip whitespace
        while i < n and text[i].isspace():
            i += 1
        if i >= n:
            break

        # Parse key (quoted string)
        if text[i] in ('"', "'"):
            quote = text[i]
            i += 1
            key_start = i
            while i < n and text[i] != quote:
                if text[i] == '\\':
                    i += 2
                else:
                    i += 1
            key = text[key_start:i]
            i += 1  # Skip closing quote
        else:
            # Unquoted key
            key_start = i
            while i < n and text[i] not in (':', ',', '}'):
                i += 1
            key = text[key_start:i].strip()

        # Skip whitespace and colon
        while i < n and text[i].isspace():
            i += 1
        if i < n and text[i] == ':':
            i += 1

        # Skip whitespace
        while i < n and text[i].isspace():
            i += 1

        # Parse value
        if i < n and text[i] in ('"', "'"):
            quote = text[i]
            i += 1
            value_start = i
            while i < n and text[i] != quote:
                if text[i] == '\\':
                    i += 2
                else:
                    i += 1
            value = text[value_start:i]
            i += 1
        else:
            # Handle unquoted values
            value_start = i
            brace_depth = 0
            bracket_depth = 0
            while i < n:
                if text[i] == '{' and bracket_depth == 0:
                    brace_depth += 1
                elif text[i] == '}' and bracket_depth == 0:
                    brace_depth -= 1
                elif text[i] == '[' and brace_depth == 0:
                    bracket_depth += 1
                elif text[i] == ']' and brace_depth == 0:
                    bracket_depth -= 1
                elif text[i] == ',' and brace_depth == 0 and bracket_depth == 0:
                    break
                i += 1
            value = text[value_start:i].strip()

        result[key] = value

        # Skip whitespace and comma
        while i < n and text[i].isspace():
            i += 1
        if i < n and text[i] == ',':
            i += 1

    return result

def main():
    script_path = "E:/Godot_v4.7-rc2_win64.exe/rxchallenger/drugs/drugs_script.gd"
    output_dir = "E:/Godot_v4.7-rc2_win64.exe/rxchallenger/resources/drugs"

    os.makedirs(output_dir, exist_ok=True)

    with open(script_path, 'r', encoding='utf-8') as f:
        content = f.read()

    # Extract dictionaries
    print("Extracting generic_dictionary...")
    generic_dict = extract_dictionary(content, "generic_dictionary")
    print(f"Found {len(generic_dict)} entries")

    print("Extracting drugdata_dictionary...")
    drugdata_dict = extract_dictionary(content, "drugdata_dictionary")
    print(f"Found {len(drugdata_dict)} entries")

    print("Extracting alternatives_dictionary...")
    alternatives_dict = extract_dictionary(content, "alternatives_dictionary")
    print(f"Found {len(alternatives_dict)} entries")

    # Save as JSON
    with open(os.path.join(output_dir, "generic_names.json"), 'w', encoding='utf-8') as f:
        json.dump(generic_dict, f, ensure_ascii=False, indent=2)

    with open(os.path.join(output_dir, "drug_data.json"), 'w', encoding='utf-8') as f:
        json.dump(drugdata_dict, f, ensure_ascii=False, indent=2)

    with open(os.path.join(output_dir, "alternatives.json"), 'w', encoding='utf-8') as f:
        json.dump(alternatives_dict, f, ensure_ascii=False, indent=2)

    print("Done!")

if __name__ == "__main__":
    main()