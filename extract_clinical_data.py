#!/usr/bin/env python3
"""
Extract clinical data from clinical.gd and save as JSON files.
"""

import re
import json
import os

def extract_dictionary(content, dict_name):
    """Extract a GDScript dictionary from the file content."""
    # Find the dictionary declaration
    pattern = rf'{re.escape(dict_name)}\s*:\s*Dictionary\s*=\s*\{{'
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

        # Parse key (quoted string or number)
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
            # Number key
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
            # Handle unquoted values (including multi-line strings with \n)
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

        # Convert numeric keys to strings for JSON
        try:
            int(key)
            key = str(key)
        except ValueError:
            pass

        result[key] = value

        # Skip whitespace and comma
        while i < n and text[i].isspace():
            i += 1
        if i < n and text[i] == ',':
            i += 1

    return result

def main():
    script_path = "E:/Godot_v4.7-rc2_win64.exe/rxchallenger/clinical/clinical.gd"
    output_dir = "E:/Godot_v4.7-rc2_win64.exe/rxchallenger/resources/clinical"

    os.makedirs(output_dir, exist_ok=True)

    with open(script_path, 'r', encoding='utf-8') as f:
        content = f.read()

    # Extract dictionaries
    dict_names = ["history_dic", "complaint_dic", "diagnosis_dic", "lab_dic", "interaction_dic"]

    for dict_name in dict_names:
        print(f"Extracting {dict_name}...")
        data = extract_dictionary(content, dict_name)
        if data:
            print(f"Found {len(data)} entries")
            # Save as JSON per case file
            # Group by case number
            cases = {}
            for k, v in data.items():
                case_num = str(k)
                if case_num not in cases:
                    cases[case_num] = {}
                cases[case_num][dict_name] = v

            # Save individual case files
            for case_num, case_data in cases.items():
                filename = f"case_{case_num.zfill(3)}.json"
                filepath = os.path.join(output_dir, filename)
                existing = {}
                if os.path.exists(filepath):
                    with open(filepath, 'r', encoding='utf-8') as f:
                        existing = json.load(f)
                existing.update(case_data)
                with open(filepath, 'w', encoding='utf-8') as f:
                    json.dump(existing, f, ensure_ascii=False, indent=2)
        else:
            print(f"Warning: {dict_name} not found")

    print("Done!")

if __name__ == "__main__":
    main()