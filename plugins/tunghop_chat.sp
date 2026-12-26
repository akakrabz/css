// Chat style for tungHop: role and player tags, server messages, and the color
// of the name "tungHop". Also adds !admins, and stops a player's run when an
// admin command changes how they move.
//
// The settings come from chat-style.txt, colors.txt, roles.txt and tags.txt in
// the config folder. Player chat and timer messages are sent by the timer,
// which calls the functions here.

#include <sourcemod>
#undef REQUIRE_PLUGIN
#include <shavit/core>
#include <shavit/steamid-stocks>
#include <tunghop_chat>
#include <tunghop_color>

#pragma semicolon 1
#pragma newdecls required

#define STYLE_FILE "configs/tunghop_chat.txt"
#define ROLES_FILE "configs/tunghop_roles.txt"
#define COLORS_FILE "configs/tunghop_colors.txt"
#define TAGS_FILE "configs/tunghop_tags.txt" // a link to config/tags.txt
#define PRINT_TALK 3 // the game's number for "show this in chat"

public Plugin myinfo =
{
	name = "tungHop Chat",
	author = "tungHop",
	description = "Chat tags and style",
	version = "1.1",
	url = ""
};

enum struct Role
{
	char name[32];
	char colors[MAX_COLORS_LENGTH];
	int flags;
}

enum struct PlayerTag
{
	char text[MAX_TAG_TEXT];
	char colors[MAX_COLORS_LENGTH];
}

ArrayList g_Roles;
StringMap g_Tags; // account number, as text -> PlayerTag

// What an admin has picked so far in the !settag menu.
int g_PickedAccount[MAXPLAYERS + 1];
char g_PickedName[MAXPLAYERS + 1][MAX_NAME_LENGTH];
char g_PickedColor[MAXPLAYERS + 1][16];
float g_TypingUntil[MAXPLAYERS + 1];

char g_NameColor[8] = "FF69B4";
char g_TextColor[8] = "F5F5FA";
char g_Prefix[64] = "tungHop";

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	CreateNative("TungHop_ColorName", Native_ColorName);
	CreateNative("TungHop_GetTags", Native_GetTags);
	RegPluginLibrary("tunghop_chat");
	return APLRes_Success;
}

public void OnPluginStart()
{
	LoadTranslations("common.phrases");
	g_Roles = new ArrayList(sizeof(Role));
	g_Tags = new StringMap();
	RegConsoleCmd("sm_admins", Command_Admins, "Shows which admins are online.");
	RegConsoleCmd("sm_colors", Command_Colors, "Shows the colors you can use in tags.");
	RegAdminCmd("sm_settag", Command_SetTag, ADMFLAG_BAN, "Gives a player a chat tag. Usage: sm_settag <name|Steam ID> <color> <tag>");
	RegAdminCmd("sm_removetag", Command_RemoveTag, ADMFLAG_BAN, "Removes a player's chat tag. Usage: sm_removetag <name|Steam ID>");
	RegAdminCmd("sm_reloadtags", Command_ReloadTags, ADMFLAG_BAN, "Reads config/tags.txt again.");
	HookUserMessage(GetUserMessageId("TextMsg"), Hook_TextMsg, true);
}

public void OnMapStart()
{
	LoadStyle();
	LoadColors();
	LoadRoles();
	LoadTags();
	for (int client = 1; client <= MaxClients; client++)
	{
		g_TypingUntil[client] = 0.0;
	}
}

public void OnClientDisconnect(int client)
{
	g_TypingUntil[client] = 0.0;
}

// --- Settings ---

// Reads the next line that isn't blank or a comment.
bool ReadSetting(File file, char[] line, int maxlen)
{
	while (file.ReadLine(line, maxlen))
	{
		int comment = StrContains(line, "//");
		if (comment != -1)
		{
			line[comment] = '\0';
		}
		TrimString(line);
		if (line[0] != '\0')
		{
			return true;
		}
	}
	return false;
}

File OpenSettings(const char[] name)
{
	char path[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, path, sizeof(path), name);
	File file = OpenFile(path, "r");
	if (file == null)
	{
		LogError("Couldn't open %s", path);
	}
	return file;
}

// Each line is: name = value
void LoadStyle()
{
	File file = OpenSettings(STYLE_FILE);
	if (file == null)
	{
		return;
	}

	char line[256], parts[2][128];
	while (ReadSetting(file, line, sizeof(line)))
	{
		if (ExplodeString(line, "=", parts, sizeof(parts), sizeof(parts[])) != 2)
		{
			continue;
		}
		TrimString(parts[0]);
		TrimString(parts[1]);

		if (StrEqual(parts[0], "prefix"))
		{
			strcopy(g_Prefix, sizeof(g_Prefix), parts[1]);
		}
		else if (StrEqual(parts[0], "tunghop"))
		{
			strcopy(g_NameColor, sizeof(g_NameColor), parts[1]);
		}
		else if (StrEqual(parts[0], "text"))
		{
			strcopy(g_TextColor, sizeof(g_TextColor), parts[1]);
		}
	}
	delete file;
}

// Each line is: name = RRGGBB, or RRGGBB-RRGGBB and so on for a gradient
void LoadColors()
{
	File file = OpenSettings(COLORS_FILE);
	if (file == null)
	{
		return;
	}

	g_ColorCount = 0;
	char line[256], parts[2][MAX_COLORS_LENGTH + 8], colors[MAX_COLORS_LENGTH];
	while (g_ColorCount < MAX_COLORS && ReadSetting(file, line, sizeof(line)))
	{
		if (ExplodeString(line, "=", parts, sizeof(parts), sizeof(parts[])) != 2)
		{
			continue;
		}
		TrimString(parts[0]);
		TrimString(parts[1]);
		if (FindColors(parts[1], 0, strlen(parts[1]), colors))
		{
			strcopy(g_ColorName[g_ColorCount], sizeof(g_ColorName[]), parts[0]);
			strcopy(g_ColorCode[g_ColorCount], sizeof(g_ColorCode[]), colors);
			g_ColorCount++;
		}
	}
	delete file;
}

// Each line is: Name | powers | rank | tag color
void LoadRoles()
{
	File file = OpenSettings(ROLES_FILE);
	if (file == null)
	{
		return;
	}

	g_Roles.Clear();
	char line[256], parts[4][64];
	while (ReadSetting(file, line, sizeof(line)))
	{
		int count = ExplodeString(line, "|", parts, sizeof(parts), sizeof(parts[]));
		for (int i = 0; i < count; i++)
		{
			TrimString(parts[i]);
		}
		Role role;
		if (count != 4 || !FindColors(parts[3], 0, strlen(parts[3]), role.colors))
		{
			LogError("Skipped a line in config/roles.txt that isn't \"Name | powers | rank | color\": %s", line);
			continue;
		}

		strcopy(role.name, sizeof(role.name), parts[0]);
		role.flags = ReadFlagString(parts[1]);
		g_Roles.PushArray(role);
	}
	delete file;
}

// Each line is: Steam ID | color | tag
int LoadTags()
{
	File file = OpenSettings(TAGS_FILE);
	if (file == null)
	{
		return 0;
	}

	g_Tags.Clear();
	char line[512], parts[3][256], key[16];
	PlayerTag tag;
	while (ReadSetting(file, line, sizeof(line)))
	{
		int count = ExplodeString(line, "|", parts, sizeof(parts), sizeof(parts[]), true);
		for (int i = 0; i < count; i++)
		{
			TrimString(parts[i]);
		}

		int account = SteamIDToAccountID(parts[0]);
		if (count != 3 || account == 0)
		{
			LogError("Skipped a line in config/tags.txt that isn't \"STEAM_ID | color | tag\": %s", line);
		}
		else if (!FindColors(parts[1], 0, strlen(parts[1]), tag.colors))
		{
			LogError("Skipped a tag in config/tags.txt because there's no color called \"%s\"", parts[1]);
		}
		else if (!IsTagAllowed(parts[2], tag.colors))
		{
			LogError("Skipped a tag in config/tags.txt because it's empty or too long: %s", parts[2]);
		}
		else
		{
			IntToString(account, key, sizeof(key));
			strcopy(tag.text, sizeof(tag.text), parts[2]);
			g_Tags.SetArray(key, tag, sizeof(tag));
		}
	}
	delete file;
	return g_Tags.Size;
}

// The account that a line of tags.txt is for, or 0 if it's a comment or blank.
int GetLineAccount(const char[] line)
{
	char id[64];
	strcopy(id, sizeof(id), line);
	int end = StrContains(id, "|");
	int comment = StrContains(id, "//");
	if (end == -1 || (comment != -1 && comment < end))
	{
		return 0;
	}
	id[end] = '\0';
	return SteamIDToAccountID(id);
}

// Replaces an account's line in tags.txt, or removes it if the new line is "".
// Every other line stays as it is.
bool SaveTagLine(int account, const char[] newLine)
{
	char path[PLATFORM_MAX_PATH], line[512];
	BuildPath(Path_SM, path, sizeof(path), TAGS_FILE);
	File file = OpenFile(path, "r");
	if (file == null)
	{
		return false;
	}

	ArrayList lines = new ArrayList(ByteCountToCells(sizeof(line)));
	bool saved = newLine[0] == '\0';
	while (file.ReadLine(line, sizeof(line)))
	{
		int length = strlen(line);
		while (length > 0 && (line[length - 1] == '\n' || line[length - 1] == '\r'))
		{
			line[--length] = '\0';
		}

		if (GetLineAccount(line) != account)
		{
			lines.PushString(line);
		}
		else if (!saved)
		{
			lines.PushString(newLine);
			saved = true;
		}
	}
	delete file;
	if (!saved)
	{
		lines.PushString(newLine);
	}

	file = OpenFile(path, "w");
	bool success = file != null;
	for (int i = 0; i < lines.Length && success; i++)
	{
		lines.GetString(i, line, sizeof(line));
		success = file.WriteLine("%s", line);
	}
	delete file;
	delete lines;
	return success;
}

// --- Roles ---

// The number of the player's role in the list, or -1 if they aren't an admin.
int GetRole(int client)
{
	if (g_Roles.Length == 0 || !IsClientInGame(client) || IsFakeClient(client))
	{
		return -1;
	}
	AdminId admin = GetUserAdmin(client);
	if (admin == INVALID_ADMIN_ID)
	{
		return -1;
	}

	// Admins added as "@Owner" and so on.
	Role role;
	char group[32];
	int groups = admin.GroupCount;
	for (int i = 0; i < g_Roles.Length; i++)
	{
		g_Roles.GetArray(i, role);
		for (int j = 0; j < groups; j++)
		{
			admin.GetGroup(j, group, sizeof(group));
			if (StrEqual(group, role.name, false))
			{
				return i;
			}
		}
	}

	// Admins added with letters, such as "99:z". Use the first role they have every power of.
	int flags = GetUserFlagBits(client);
	if (flags & ADMFLAG_ROOT)
	{
		return 0;
	}
	for (int i = 0; i < g_Roles.Length; i++)
	{
		g_Roles.GetArray(i, role);
		if (role.flags != 0 && (flags & role.flags) == role.flags)
		{
			return i;
		}
	}
	return (flags & ADMFLAG_GENERIC) ? g_Roles.Length - 1 : -1;
}

// Writes a player's role tag and personal tag. Either one can be left out, with
// a role of -1 or an account of 0. Gradients get as smooth as "room" allows.
void WriteTags(int role, int account, char[] tags, int maxlen, int room)
{
	tags[0] = '\0';
	Role info;
	PlayerTag tag;
	bool hasTag = GetPlayerTag(account, tag);
	if (role == -1 && !hasTag)
	{
		return;
	}
	if (role != -1)
	{
		g_Roles.GetArray(role, info);
	}

	// Try the smoothest gradient first. One color per tag has to do if nothing fits.
	bool last = false;
	for (int step = 1; !last; step++)
	{
		last = step > MAX_TAG_LETTERS + 2;
		int limit = last || room > maxlen ? maxlen : room;
		int length = 0;
		if (role != -1)
		{
			length = AddTag(tags, length, limit, info.name, info.colors, step);
		}
		if (length != -1 && hasTag)
		{
			length = AddTag(tags, length, limit, tag.text, tag.colors, step);
		}
		if (length != -1)
		{
			return;
		}
		tags[0] = '\0';
	}
}

public Action Command_Admins(int client, int args)
{
	// List them by role, highest first.
	int total = 0;
	char tag[160];
	for (int role = 0; role < g_Roles.Length; role++)
	{
		for (int player = 1; player <= MaxClients; player++)
		{
			if (!IsClientInGame(player) || GetRole(player) != role)
			{
				continue;
			}
			if (total++ == 0)
			{
				Tell(client, "Admins online:");
			}
			WriteTags(role, 0, tag, sizeof(tag), sizeof(tag));
			TellLine(client, "%s\x07%s%N", tag, g_TextColor, player);
		}
	}
	if (total == 0)
	{
		Tell(client, "No admins are online right now.");
	}
	return Plugin_Handled;
}

// --- Player tags ---

public Action Command_Colors(int client, int args)
{
	ShowColors(client);
	return Plugin_Handled;
}

// Shows each color's name in that color, on as many lines as it takes.
void ShowColors(int client)
{
	Tell(client, "Colors. You can also use a web color code, such as FF69B4, or a mix, such as pink-blue:");
	char line[TUNGHOP_MAX_CHAT];
	int length = 0;
	for (int i = 0; i < g_ColorCount; i++)
	{
		int letters = strlen(g_ColorName[i]);
		int added = AddColored(line, length, sizeof(line) - 1, g_ColorName[i], 0, letters, g_ColorCode[i], 1);
		if (added == -1)
		{
			line[length] = '\0';
			TellLine(client, "%s", line);
			added = AddColored(line, 0, sizeof(line) - 1, g_ColorName[i], 0, letters, g_ColorCode[i], 1);
		}
		length = added;
		line[length++] = ' ';
		line[length] = '\0';
	}
	if (length > 0)
	{
		TellLine(client, "%s", line);
	}
}

public Action Command_ReloadTags(int client, int args)
{
	Tell(client, "Loaded %d tags from tags.txt.", LoadTags());
	return Plugin_Handled;
}

public Action Command_SetTag(int client, int args)
{
	char text[256], who[64], color[80];
	GetCmdArgString(text, sizeof(text));
	TrimString(text);
	if (text[0] == '\0' && client != 0)
	{
		ShowPlayerMenu(client);
		return Plugin_Handled;
	}

	int pos = BreakString(text, who, sizeof(who));
	int next = pos == -1 ? -1 : BreakString(text[pos], color, sizeof(color));
	if (next == -1)
	{
		Tell(client, "Usage: !settag NAME COLOR TAG, such as !settag Kiwi pink-blue Bhop God");
		return Plugin_Handled;
	}

	int account;
	char name[MAX_NAME_LENGTH];
	if (FindTagTarget(client, who, account, name))
	{
		StripQuotes(text[pos + next]);
		GiveTag(client, account, name, color, text[pos + next]);
	}
	return Plugin_Handled;
}

public Action Command_RemoveTag(int client, int args)
{
	char who[64];
	GetCmdArgString(who, sizeof(who));
	TrimString(who);
	StripQuotes(who);
	if (who[0] == '\0')
	{
		Tell(client, "Usage: !removetag NAME");
		return Plugin_Handled;
	}

	int account;
	char name[MAX_NAME_LENGTH];
	if (FindTagTarget(client, who, account, name))
	{
		RemoveTag(client, account, name);
	}
	return Plugin_Handled;
}

// Finds a player by name, or anyone by Steam ID, even if they aren't online.
bool FindTagTarget(int client, const char[] who, int &account, char name[MAX_NAME_LENGTH])
{
	bool isSteamID = StrContains(who, "U:1:") != -1 || StrContains(who, "STEAM_") == 0
		|| (strlen(who) == 17 && StrContains(who, "765") == 0);
	if (!isSteamID)
	{
		int target = FindTarget(client, who, true);
		if (target == -1)
		{
			return false; // FindTarget has already said why
		}
		account = GetSteamAccountID(target);
		GetClientName(target, name, sizeof(name));
		if (account == 0)
		{
			Tell(client, "Steam hasn't confirmed %s's account yet. Try again in a moment.", name);
		}
		return account != 0;
	}

	account = SteamIDToAccountID(who);
	if (account == 0)
	{
		Tell(client, "\"%s\" isn't a Steam ID. It should look like [U:1:12345678].", who);
		return false;
	}
	AccountIDToSteamID3(account, name, sizeof(name));
	AdminId admin = FindAdminByIdentity(AUTHMETHOD_STEAM, name);
	if (client != 0 && admin != INVALID_ADMIN_ID && !CanAdminTarget(GetUserAdmin(client), admin))
	{
		Tell(client, "You can't change that admin's tag.");
		return false;
	}
	int player = FindPlayer(account);
	if (player != 0)
	{
		GetClientName(player, name, sizeof(name));
	}
	return true;
}

int FindPlayer(int account)
{
	for (int player = 1; player <= MaxClients; player++)
	{
		if (IsClientInGame(player) && !IsFakeClient(player) && GetSteamAccountID(player) == account)
		{
			return player;
		}
	}
	return 0;
}

bool GetPlayerTag(int account, PlayerTag tag)
{
	char key[16];
	IntToString(account, key, sizeof(key));
	return g_Tags.GetArray(key, tag, sizeof(tag));
}

void GiveTag(int client, int account, const char[] name, const char[] color, const char[] typed)
{
	char colors[MAX_COLORS_LENGTH], text[MAX_TAG_TEXT];
	if (!FindColors(color, 0, strlen(color), colors))
	{
		Tell(client, "There's no color called \"%s\". Type !colors to see them.", color);
		return;
	}

	strcopy(text, sizeof(text), typed);
	ReplaceString(text, sizeof(text), "//", "/"); // starts a comment in tags.txt
	TrimString(text);
	if (!IsTagAllowed(text, colors))
	{
		Tell(client, "That tag is empty or too long. Tags can have up to %d letters.", MAX_TAG_LETTERS);
		return;
	}

	// Don't let a player's tag look like an admin role.
	char plain[MAX_TAG_LENGTH], roleTag[40];
	AddTag(plain, 0, sizeof(plain), text, colors, MAX_TAG_TEXT);
	RemoveColors(plain);
	Role role;
	for (int i = 0; i < g_Roles.Length; i++)
	{
		g_Roles.GetArray(i, role);
		FormatEx(roleTag, sizeof(roleTag), "[%s] ", role.name);
		if (StrEqual(plain, roleTag, false))
		{
			Tell(client, "That tag is the name of an admin role. Give roles in admins.ini instead.");
			return;
		}
	}

	char line[512];
	FormatEx(line, sizeof(line), "[U:1:%u] | %s | %s  // %s", account, color, text, name);
	if (!SaveTagLine(account, line))
	{
		Tell(client, "Couldn't save the tag to tags.txt.");
		return;
	}
	LoadTags();
	LogAction(client, -1, "\"%L\" gave [U:1:%u] (%s) the tag \"%s\"", client, account, name, text);

	char tag[160];
	WriteTags(-1, account, tag, sizeof(tag), sizeof(tag));
	Tell(client, "%s now has the tag %s", name, tag);
	int player = FindPlayer(account);
	if (player != 0 && player != client)
	{
		Tell(player, "You now have the tag %s", tag);
	}
}

void RemoveTag(int client, int account, const char[] name)
{
	PlayerTag tag;
	if (!GetPlayerTag(account, tag))
	{
		Tell(client, "%s doesn't have a tag.", name);
		return;
	}
	if (!SaveTagLine(account, ""))
	{
		Tell(client, "Couldn't save the change to tags.txt.");
		return;
	}
	LoadTags();
	LogAction(client, -1, "\"%L\" removed the tag of [U:1:%u] (%s)", client, account, name);
	Tell(client, "Removed %s's tag.", name);
}

// !settag without anything after it: pick a player, pick a color, type the tag.
void ShowPlayerMenu(int client)
{
	Menu menu = new Menu(MenuHandler_Player);
	menu.SetTitle("Whose tag?\n ");
	char userid[12], label[MAX_NAME_LENGTH + MAX_TAG_LENGTH], tag[MAX_TAG_LENGTH];
	for (int player = 1; player <= MaxClients; player++)
	{
		if (!IsClientInGame(player) || IsFakeClient(player) || GetSteamAccountID(player) == 0
			|| !CanUserTarget(client, player))
		{
			continue;
		}
		WriteTags(-1, GetSteamAccountID(player), tag, sizeof(tag), 0);
		RemoveColors(tag);
		FormatEx(label, sizeof(label), "%s%N", tag, player);
		IntToString(GetClientUserId(player), userid, sizeof(userid));
		menu.AddItem(userid, label);
	}
	menu.Display(client, MENU_TIME_FOREVER);
}

public int MenuHandler_Player(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select)
	{
		char userid[12];
		menu.GetItem(item, userid, sizeof(userid));
		int player = GetClientOfUserId(StringToInt(userid));
		if (player == 0 || GetSteamAccountID(player) == 0)
		{
			Tell(client, "That player has left.");
		}
		else
		{
			g_PickedAccount[client] = GetSteamAccountID(player);
			GetClientName(player, g_PickedName[client], sizeof(g_PickedName[]));
			ShowColorMenu(client);
		}
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

void ShowColorMenu(int client)
{
	Menu menu = new Menu(MenuHandler_Color);
	menu.SetTitle("Tag color for %s\n ", g_PickedName[client]);
	menu.ExitBackButton = true;
	PlayerTag tag;
	if (GetPlayerTag(g_PickedAccount[client], tag))
	{
		menu.AddItem("", "Remove their tag");
	}
	for (int i = 0; i < g_ColorCount; i++)
	{
		menu.AddItem(g_ColorName[i], g_ColorName[i]);
	}
	menu.Display(client, MENU_TIME_FOREVER);
	ShowColors(client); // menus can't show colors, so show them in chat
}

public int MenuHandler_Color(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select)
	{
		menu.GetItem(item, g_PickedColor[client], sizeof(g_PickedColor[]));
		if (g_PickedColor[client][0] == '\0')
		{
			RemoveTag(client, g_PickedAccount[client], g_PickedName[client]);
		}
		else
		{
			g_TypingUntil[client] = GetGameTime() + 60.0;
			Tell(client, "Now type the tag for %s in chat, or type cancel.", g_PickedName[client]);
		}
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
	{
		ShowPlayerMenu(client);
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

public Action OnClientSayCommand(int client, const char[] command, const char[] sArgs)
{
	if (client < 1 || g_TypingUntil[client] == 0.0)
	{
		return Plugin_Continue;
	}

	bool expired = GetGameTime() > g_TypingUntil[client];
	g_TypingUntil[client] = 0.0;
	if (expired || sArgs[0] == '!' || sArgs[0] == '/' || !CheckCommandAccess(client, "sm_settag", ADMFLAG_BAN))
	{
		return Plugin_Continue;
	}

	if (StrEqual(sArgs, "cancel", false))
	{
		Tell(client, "Cancelled.");
	}
	else
	{
		GiveTag(client, g_PickedAccount[client], g_PickedName[client], g_PickedColor[client], sArgs);
	}
	return Plugin_Handled;
}

// --- Functions for the timer plugins ---

public any Native_ColorName(Handle plugin, int numParams)
{
	int maxlen = GetNativeCell(2);
	char[] text = new char[maxlen];
	GetNativeString(1, text, maxlen);
	ColorServerName(text, maxlen, g_NameColor);
	SetNativeString(1, text, maxlen);
	return 0;
}

public any Native_GetTags(Handle plugin, int numParams)
{
	int client = GetNativeCell(1);
	char tags[TUNGHOP_MAX_CHAT];
	WriteTags(GetRole(client), IsFakeClient(client) ? 0 : GetSteamAccountID(client), tags, sizeof(tags), GetNativeCell(4));
	SetNativeString(2, tags, GetNativeCell(3));
	return 0;
}

// --- Messages from SourceMod and other plugins ---

void FormatServerMessage(char[] styled, int maxlen, const char[] text)
{
	FormatEx(styled, maxlen, "\x01\x07%s%s \x07%s%s", g_NameColor, g_Prefix, g_TextColor, text);
}

// Answers a command, in chat or in the server's console.
void Tell(int client, const char[] format, any ...)
{
	char text[TUNGHOP_MAX_CHAT], styled[512];
	SetGlobalTransTarget(client);
	VFormat(text, sizeof(text), format, 3);
	FormatServerMessage(styled, sizeof(styled), text);
	TellLine(client, "%s", styled);
}

// The same, without the server's prefix.
void TellLine(int client, const char[] format, any ...)
{
	char text[512];
	VFormat(text, sizeof(text), format, 3);
	if (client == 0)
	{
		RemoveColors(text);
		PrintToServer("%s", text);
		return;
	}
	ColorServerName(text, TUNGHOP_MAX_CHAT, g_NameColor);
	int players[1];
	players[0] = client;
	SendChat(players, 1, text);
}

// These start with "[SM]". Swap that for the server's prefix and colors.
public Action Hook_TextMsg(UserMsg id, BfRead msg, const int[] players, int playersNum, bool reliable, bool init)
{
	if (msg.ReadByte() != PRINT_TALK)
	{
		return Plugin_Continue;
	}

	char text[TUNGHOP_MAX_CHAT + 3];
	msg.ReadString(text, sizeof(text));

	int start = 0;
	while (text[start] >= 1 && text[start] <= 6)
	{
		start++;
	}

	char styled[512];
	if (strncmp(text[start], "[SM]", 4) == 0)
	{
		start += text[start + 4] == ' ' ? 5 : 4;
		FormatServerMessage(styled, sizeof(styled), text[start]);
	}
	else if (StrContains(text, "tunghop", false) != -1 || StrContains(text, "tung hop", false) != -1)
	{
		strcopy(styled, sizeof(styled), text);
	}
	else
	{
		return Plugin_Continue;
	}
	ColorServerName(styled, TUNGHOP_MAX_CHAT, g_NameColor);

	// A message can't be sent from inside this function, so send it on the next frame.
	DataPack pack = new DataPack();
	pack.WriteString(styled);
	pack.WriteCell(playersNum);
	for (int i = 0; i < playersNum; i++)
	{
		pack.WriteCell(GetClientUserId(players[i]));
	}
	RequestFrame(Frame_SendChat, pack);
	return Plugin_Handled;
}

void Frame_SendChat(DataPack pack)
{
	pack.Reset();
	char text[TUNGHOP_MAX_CHAT];
	pack.ReadString(text, sizeof(text));

	int players[MAXPLAYERS + 1];
	int count = 0;
	for (int left = pack.ReadCell(); left > 0; left--)
	{
		int client = GetClientOfUserId(pack.ReadCell());
		if (client != 0 && IsClientInGame(client))
		{
			players[count++] = client;
		}
	}
	delete pack;
	if (count != 0)
	{
		SendChat(players, count, text);
	}
}

void SendChat(const int[] players, int count, const char[] text)
{
	// Block hooks, because the timer drops chat it doesn't recognize.
	BfWrite msg = UserMessageToBfWrite(StartMessage("SayText2", players, count, USERMSG_RELIABLE | USERMSG_BLOCKHOOKS));
	msg.WriteByte(0);
	msg.WriteByte(true);
	msg.WriteString(text);
	EndMessage();
}

// --- Fair records ---

// Stops the run of anyone whose speed, health or position was changed by an
// admin command, so it can't end up as a record.
public Action OnLogAction(Handle source, Identity ident, int client, int target, const char[] message)
{
	if (ident != Identity_Plugin || !LibraryExists("shavit"))
	{
		return Plugin_Continue;
	}

	char plugin[PLATFORM_MAX_PATH];
	GetPluginFilename(source, plugin, sizeof(plugin));
	if (!StrEqual(plugin, "ExtraCommands.smx") && !StrEqual(plugin, "Teleport.smx"))
	{
		return Plugin_Continue;
	}

	static const char changes[][] = { " set speed ", " teleported ", " brought ", " godmode ", " set health ", " set model scale " };
	bool changed = false;
	for (int i = 0; i < sizeof(changes) && !changed; i++)
	{
		changed = StrContains(message, changes[i]) != -1;
	}
	if (!changed)
	{
		return Plugin_Continue;
	}

	// There's no single target when the command was used on a group of players.
	for (int player = 1; player <= MaxClients; player++)
	{
		if ((target < 1 || player == target) && IsClientInGame(player) && !IsFakeClient(player)
			&& Shavit_GetTimerStatus(player) != Timer_Stopped)
		{
			Shavit_StopTimer(player);
			Shavit_PrintToChat(player, "Your run was stopped because an admin command was used on you.");
		}
	}
	return Plugin_Continue;
}
