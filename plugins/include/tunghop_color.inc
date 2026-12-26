// Chat colors: named colors, player tags, and the color of the name "tungHop".
// Uses no SourceMod functions, so it can be tested outside the game.

#if defined _tunghop_color_included
	#endinput
#endif
#define _tunghop_color_included

#define MAX_COLORS 64
#define MAX_COLORS_LENGTH 56 // 8 colors, with a "-" between them
#define MAX_TAG_LETTERS 24
#define MAX_TAG_TEXT 128
#define MAX_TAG_LENGTH 80 // the most a tag can use when it has as few colors as possible

int g_ColorCount;
char g_ColorName[MAX_COLORS][16];
char g_ColorCode[MAX_COLORS][MAX_COLORS_LENGTH];

stock int SmallLetter(int letter)
{
	return letter >= 'A' && letter <= 'Z' ? letter + 'a' - 'A' : letter;
}

// Turns part of a text into colors. One color is a name such as "pink", or a
// code such as "FF69B4" or "#FF69B4". A gradient has 2 to 8 of them with a "-"
// in between. The result is "RRGGBB", or "RRGGBB-RRGGBB" and so on.
stock bool FindColors(const char[] text, int start, int length, char colors[MAX_COLORS_LENGTH])
{
	char result[MAX_COLORS_LENGTH];
	int written = 0;
	int end = start + length;
	for (int from = start; from <= end; from++)
	{
		int to = from;
		while (to < end && text[to] != '-')
		{
			to++;
		}
		if (!AddColor(text, from, to, result, written))
		{
			return false;
		}
		from = to;
	}
	colors = result;
	return true;
}

// Adds one color, or a named gradient, to a list of colors.
stock bool AddColor(const char[] text, int from, int to, char list[MAX_COLORS_LENGTH], int &written)
{
	while (from < to && text[from] == ' ')
	{
		from++;
	}
	while (from < to && text[to - 1] == ' ')
	{
		to--;
	}
	if (text[from] == '#' && to - from == 7)
	{
		from++;
	}

	char found[MAX_COLORS_LENGTH];
	int length = 0;
	bool isCode = to - from == 6;
	for (int i = from; i < to && isCode; i++)
	{
		isCode = HexValue(text[i]) != -1;
	}
	if (isCode)
	{
		while (length < 6)
		{
			found[length] = text[from + length];
			length++;
		}
	}
	for (int color = 0; color < g_ColorCount && length == 0; color++)
	{
		int i = 0;
		while (from + i < to && g_ColorName[color][i] != '\0' && g_ColorName[color][i] == SmallLetter(text[from + i]))
		{
			i++;
		}
		if (i > 0 && from + i == to && g_ColorName[color][i] == '\0')
		{
			while (g_ColorCode[color][length] != '\0')
			{
				found[length] = g_ColorCode[color][length];
				length++;
			}
		}
	}

	if (length == 0 || written + length + 1 >= MAX_COLORS_LENGTH)
	{
		return false;
	}
	if (written > 0)
	{
		list[written++] = '-';
	}
	for (int i = 0; i < length; i++)
	{
		list[written++] = found[i];
	}
	list[written] = '\0';
	return true;
}

// 0 to 15, or -1 if the letter isn't part of a color code.
stock int HexValue(int letter)
{
	letter = SmallLetter(letter);
	if (letter >= '0' && letter <= '9')
	{
		return letter - '0';
	}
	return letter >= 'a' && letter <= 'f' ? letter - 'a' + 10 : -1;
}

// Adds part of a text to a message, fading through its colors. "step" is how
// many letters share a color: 1 is smoothest, and more makes the message shorter.
// Returns the new length, or -1 if it doesn't fit.
stock int AddColored(char[] message, int written, int maxlen, const char[] text, int start, int end, const char[] colors, int step)
{
	char digits[] = "0123456789ABCDEF";
	int letters = 0;
	for (int i = start; i < end; i++)
	{
		if ((text[i] & 0xC0) != 0x80)
		{
			letters++;
		}
	}
	int stops = 0;
	while (colors[stops * 7] != '\0')
	{
		stops++;
		if (colors[stops * 7 - 1] == '\0')
		{
			break;
		}
	}

	int letter = 0;
	bool recolor = false;
	for (int i = start; i < end; i++)
	{
		if ((text[i] & 0xC0) != 0x80)
		{
			if (letter == 0 || (stops > 1 && letter % step == 0))
			{
				recolor = true;
			}

			// Spaces have no color, so save the code for the next letter.
			if (recolor && text[i] != ' ')
			{
				if (written + 7 >= maxlen)
				{
					return -1;
				}

				// Use the color at the middle of the letters that share it.
				int first = letter - letter % step;
				int last = first + step - 1;
				if (last > letters - 1)
				{
					last = letters - 1;
				}
				int place = letters < 2 ? 0 : (first + last) * (stops - 1) * 128 / (letters - 1);
				int stop = place / 256;
				int part = place % 256;

				message[written++] = 7;
				for (int channel = 0; channel < 3; channel++)
				{
					int at = stop * 7 + channel * 2;
					int value = HexValue(colors[at]) * 16 + HexValue(colors[at + 1]);
					if (part > 0)
					{
						int next = HexValue(colors[at + 7]) * 16 + HexValue(colors[at + 8]);
						value += (next - value) * part / 256;
					}
					message[written++] = digits[value / 16];
					message[written++] = digits[value % 16];
				}
				recolor = false;
			}
			letter++;
		}

		if (written + 1 >= maxlen)
		{
			return -1;
		}
		message[written++] = text[i];
	}
	return written;
}

// Adds a "[text] " tag to a message. {color} inside the text changes the color
// from there on. Returns the new length, or -1 if it doesn't fit.
stock int AddTag(char[] message, int written, int maxlen, const char[] text, const char[] colors, int step)
{
	// Put the brackets on, and leave out control characters.
	char tag[MAX_TAG_TEXT + 2];
	int length = 0;
	tag[length++] = '[';
	for (int i = 0; text[i] != '\0' && length < MAX_TAG_TEXT; i++)
	{
		if (text[i] >= ' ')
		{
			tag[length++] = text[i];
		}
	}
	tag[length++] = ']';

	char current[MAX_COLORS_LENGTH], found[MAX_COLORS_LENGTH];
	for (int i = 0; colors[i] != '\0'; i++)
	{
		current[i] = colors[i];
	}

	int start = 0;
	bool recolored = false;
	for (int pos = 0; pos < length; pos++)
	{
		int end = pos + 1;
		while (tag[pos] == '{' && end < length && tag[end] != '}')
		{
			end++;
		}
		if (tag[pos] != '{' || end == length || !FindColors(tag, pos + 1, end - pos - 1, found))
		{
			continue;
		}

		written = AddColored(message, written, maxlen, tag, start, pos, current, step);
		if (written == -1)
		{
			return -1;
		}
		current = found;
		recolored = true;
		start = end + 1;
		pos = end;
	}

	// The last bracket matches the first one, so it ends in the tag's last color.
	written = AddColored(message, written, maxlen, tag, start, recolored ? length - 1 : length, current, step);
	if (written != -1 && recolored)
	{
		int last = 0;
		while (colors[last] != '\0')
		{
			last++;
		}
		char bracket[8];
		for (int i = 0; i < 6; i++)
		{
			bracket[i] = colors[last - 6 + i];
		}
		written = AddColored(message, written, maxlen, tag, length - 1, length, bracket, 1);
	}
	if (written == -1 || written + 1 >= maxlen)
	{
		return -1;
	}
	message[written++] = ' ';
	message[written] = '\0';
	return written;
}

// Whether a tag has 1 to 24 letters, and few enough colors to fit in chat.
stock bool IsTagAllowed(const char[] text, const char[] colors)
{
	char tag[MAX_TAG_LENGTH];
	if (AddTag(tag, 0, sizeof(tag), text, colors, MAX_TAG_TEXT) == -1)
	{
		return false;
	}
	RemoveColors(tag);
	int letters = 0;
	bool visible = false;
	for (int i = 0; tag[i] != '\0'; i++)
	{
		if ((tag[i] & 0xC0) != 0x80)
		{
			letters++;
		}
		visible = visible || (tag[i] != ' ' && tag[i] != '[' && tag[i] != ']');
	}
	return visible && letters - 3 <= MAX_TAG_LETTERS; // without "[", "]" and the space
}

// Removes the color codes from a message in place.
stock void RemoveColors(char[] text)
{
	int written = 0;
	int pos = 0;
	while (text[pos] != '\0')
	{
		int count = ColorCodeLength(text, pos);
		if (count > 0)
		{
			pos += count;
		}
		else
		{
			text[written++] = text[pos++];
		}
	}
	text[written] = '\0';
}

// How many characters the color code at this position takes up, or 0 if it isn't one.
// 7 is followed by RRGGBB and 8 by RRGGBBAA. 1 to 6 are the game's own colors.
stock int ColorCodeLength(const char[] text, int pos)
{
	int code = text[pos];
	if (code < 1 || code > 8)
	{
		return 0;
	}

	int length = code == 7 ? 7 : (code == 8 ? 9 : 1);
	for (int i = 1; i < length; i++)
	{
		if (text[pos + i] == '\0')
		{
			return i;
		}
	}
	return length;
}

// How many characters "tungHop" or "tung hop" takes up at this position, in any
// mix of capitals, or 0 if it isn't there.
stock int ServerNameLength(const char[] text, int pos)
{
	char name[] = "tunghop";
	int length = 0;
	for (int i = 0; name[i] != '\0'; i++)
	{
		if (i == 4 && text[pos + length] == ' ')
		{
			length++;
		}

		if (SmallLetter(text[pos + length]) != name[i])
		{
			return 0;
		}
		length++;
	}
	return length;
}

// Colors the server's name and then goes back to the color that was in use.
// "color" is RRGGBB. Text that would no longer fit in maxlen stays uncolored.
stock void ColorServerName(char[] text, int maxlen, const char[] color)
{
	int length = 0;
	while (text[length] != '\0')
	{
		length++;
	}
	if (length >= maxlen)
	{
		// Cut to size, without leaving half of a character that takes several bytes.
		length = maxlen - 1;
		while (length > 0 && (text[length] & 0xC0) == 0x80)
		{
			length--;
		}
		text[length] = '\0';
	}

	int room = maxlen - 1 - length;
	char[] result = new char[maxlen];
	int written = 0;

	// The color in use, as the code that switches to it. 1 is the normal chat color.
	char current[10];
	current[0] = 1;
	int currentLength = 1;

	int pos = 0;
	while (text[pos] != '\0')
	{
		int count = ColorCodeLength(text, pos);
		if (count > 0)
		{
			for (int i = 0; i < count; i++)
			{
				current[i] = text[pos];
				result[written++] = text[pos++];
			}
			currentLength = count;
			continue;
		}

		count = ServerNameLength(text, pos);
		if (count == 0)
		{
			result[written++] = text[pos++];
			continue;
		}

		bool colored = current[0] == 7 && currentLength == 7;
		for (int i = 0; i < 6 && colored; i++)
		{
			colored = (current[i + 1] | 0x20) == (color[i] | 0x20);
		}

		bool wrap = !colored && room >= 7 + currentLength;
		if (wrap)
		{
			room -= 7 + currentLength;
			result[written++] = 7;
			for (int i = 0; i < 6; i++)
			{
				result[written++] = color[i];
			}
		}
		for (int i = 0; i < count; i++)
		{
			result[written++] = text[pos++];
		}
		if (wrap)
		{
			for (int i = 0; i < currentLength; i++)
			{
				result[written++] = current[i];
			}
		}
	}

	for (int i = 0; i < written; i++)
	{
		text[i] = result[i];
	}
	text[written] = '\0';
}
