// Welcome screens for tungHop. Everyone who joins gets the next one, and admins
// get the staff one. start.sh makes the pages from config/motd.txt, config/motds
// and config/motd-staff.txt. Also adds !motd and !staff.

#include <sourcemod>
#include <sdktools>

#pragma semicolon 1
#pragma newdecls required

#define PAGE_FOLDER "configs/tunghop_motd"
#define MAX_PAGE 2048 // the game's limit
#define STAFF_PAGE "tunghop_staff"

public Plugin myinfo =
{
	name = "tungHop Welcome Screens",
	author = "tungHop",
	description = "Changes the welcome screen for each player",
	version = "1.0",
	url = ""
};

ArrayList g_Pages; // the web version of each page
ArrayList g_TextPages; // the same pages, for players who turned web pages off
int g_Page;
bool g_HasStaffPage;
bool g_Sending; // true while this plugin is the one opening a screen

public void OnPluginStart()
{
	g_Pages = new ArrayList(ByteCountToCells(MAX_PAGE));
	g_TextPages = new ArrayList(ByteCountToCells(MAX_PAGE));
	RegConsoleCmd("sm_motd", Command_Motd, "Shows another welcome screen.");
	RegAdminCmd("sm_staff", Command_Staff, ADMFLAG_GENERIC, "Shows the staff screen.");

	UserMsg message = GetUserMessageId("VGUIMenu");
	if (message != INVALID_MESSAGE_ID)
	{
		HookUserMessage(message, Hook_OpenScreen, true);
	}
}

public void OnMapStart()
{
	g_Pages.Clear();
	g_TextPages.Clear();

	char name[16], page[MAX_PAGE], text[MAX_PAGE];
	for (int i = 1; ; i++)
	{
		FormatEx(name, sizeof(name), "%d.html", i);
		if (!ReadPage(name, page, sizeof(page)))
		{
			break;
		}
		FormatEx(name, sizeof(name), "%d.txt", i);
		if (!ReadPage(name, text, sizeof(text)))
		{
			break;
		}
		// Put each page in a random place, so the order changes with the map.
		int place = GetRandomInt(0, g_Pages.Length);
		if (place == g_Pages.Length)
		{
			g_Pages.PushString(page);
			g_TextPages.PushString(text);
		}
		else
		{
			g_Pages.ShiftUp(place);
			g_Pages.SetString(place, page);
			g_TextPages.ShiftUp(place);
			g_TextPages.SetString(place, text);
		}
	}

	g_HasStaffPage = ReadPage("staff.html", page, sizeof(page)) && SetScreen(STAFF_PAGE, page);
	g_Page = 0;
	NextPage();
}

bool ReadPage(const char[] name, char[] page, int maxlen)
{
	char path[PLATFORM_MAX_PATH];
	BuildPath(Path_SM, path, sizeof(path), "%s/%s", PAGE_FOLDER, name);
	if (!FileExists(path))
	{
		return false;
	}
	File file = OpenFile(path, "r");
	if (file == null)
	{
		return false;
	}
	page[0] = '\0';
	file.ReadString(page, maxlen);
	delete file;
	return page[0] != '\0';
}

// Screens are stored in a list that the game sends to every player.
bool SetScreen(const char[] name, const char[] page)
{
	int table = FindStringTable("InfoPanel");
	if (table == INVALID_STRING_TABLE)
	{
		return false;
	}
	bool locked = LockStringTables(false);
	int index = FindStringIndex(table, name);
	if (index == INVALID_STRING_INDEX)
	{
		AddToStringTable(table, name, page, strlen(page) + 1);
	}
	else
	{
		SetStringTableData(table, index, page, strlen(page) + 1);
	}
	LockStringTables(locked);
	return true;
}

void NextPage()
{
	if (g_Pages.Length == 0)
	{
		return;
	}
	char page[MAX_PAGE];
	g_Page = (g_Page + 1) % g_Pages.Length;
	g_Pages.GetString(g_Page, page, sizeof(page));
	SetScreen("motd", page);
	g_TextPages.GetString(g_Page, page, sizeof(page));
	SetScreen("motd_text", page);
}

public void OnClientConnected(int client)
{
	if (!IsFakeClient(client))
	{
		NextPage();
	}
}

// When the game opens the welcome screen for an admin, open the staff one instead.
public Action Hook_OpenScreen(UserMsg id, BfRead message, const int[] players, int count, bool reliable, bool init)
{
	if (g_Sending || !g_HasStaffPage || count != 1 || !IsStaff(players[0]))
	{
		return Plugin_Continue;
	}

	char key[32], value[256];
	message.ReadString(key, sizeof(key));
	if (!StrEqual(key, "info"))
	{
		return Plugin_Continue;
	}

	bool welcome = false;
	KeyValues data = new KeyValues("data");
	message.ReadByte(); // 1 to open the screen, 0 to close it
	for (int left = message.ReadByte(); left > 0; left--)
	{
		message.ReadString(key, sizeof(key));
		message.ReadString(value, sizeof(value));
		if (StrEqual(key, "msg") && StrEqual(value, "motd"))
		{
			welcome = true;
			strcopy(value, sizeof(value), STAFF_PAGE);
		}
		data.SetString(key, value);
	}
	if (!welcome)
	{
		delete data;
		return Plugin_Continue;
	}

	// Nothing can be sent from in here, so wait a moment.
	DataPack pack = new DataPack();
	pack.WriteCell(GetClientUserId(players[0]));
	pack.WriteCell(data);
	RequestFrame(OpenStaffScreen, pack);
	return Plugin_Handled;
}

void OpenStaffScreen(DataPack pack)
{
	pack.Reset();
	int client = GetClientOfUserId(pack.ReadCell());
	KeyValues data = pack.ReadCell();
	delete pack;
	if (client != 0 && IsClientInGame(client))
	{
		g_Sending = true;
		ShowVGUIPanel(client, "info", data);
		g_Sending = false;
	}
	delete data;
}

bool IsStaff(int client)
{
	return IsClientInGame(client) && !IsFakeClient(client) && CheckCommandAccess(client, "sm_staff", ADMFLAG_GENERIC);
}

void OpenScreen(int client, const char[] name)
{
	g_Sending = true;
	ShowMOTDPanel(client, "tungHop", name, MOTDPANEL_TYPE_INDEX);
	g_Sending = false;
}

public Action Command_Motd(int client, int args)
{
	if (client != 0)
	{
		NextPage();
		// Give the new page time to reach the player first.
		CreateTimer(0.3, Timer_ShowMotd, GetClientUserId(client), TIMER_FLAG_NO_MAPCHANGE);
	}
	return Plugin_Handled;
}

public Action Timer_ShowMotd(Handle timer, int userid)
{
	int client = GetClientOfUserId(userid);
	if (client != 0 && IsClientInGame(client))
	{
		OpenScreen(client, "motd");
	}
	return Plugin_Stop;
}

public Action Command_Staff(int client, int args)
{
	if (client != 0 && g_HasStaffPage)
	{
		OpenScreen(client, STAFF_PAGE);
	}
	return Plugin_Handled;
}
