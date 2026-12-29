// Tells players which zones a map has and the commands that take them there, such
// as "!b 1" for the first bonus. Shows when they first spawn on a map, and with
// !zonelist.

#include <sourcemod>
#include <shavit/core>
#include <shavit/zones>

#pragma semicolon 1
#pragma newdecls required

#define STAGE_LIMIT 100
#define MAX_TRIES 5 // the timer can take a while to load a map's zones

public Plugin myinfo =
{
	name = "tungHop Zone List",
	author = "tungHop",
	description = "Shows the map's zones in chat",
	version = "1.0",
	url = ""
};

chatstrings_t g_Chat;
bool g_Told[MAXPLAYERS + 1];

public void OnPluginStart()
{
	RegConsoleCmd("sm_zonelist", Command_ZoneList, "Shows the map's zones and how to get to them.");
	HookEvent("player_spawn", Event_PlayerSpawn);
}

public void OnClientConnected(int client)
{
	g_Told[client] = false;
}

public void OnClientDisconnect(int client)
{
	g_Told[client] = false;
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	int client = GetClientOfUserId(event.GetInt("userid"));
	if (client == 0 || g_Told[client] || IsFakeClient(client) || GetClientTeam(client) <= 1)
	{
		return;
	}
	g_Told[client] = true;
	ShowLater(client, 3.0, 1);
}

void ShowLater(int client, float seconds, int tries)
{
	DataPack pack;
	CreateDataTimer(seconds, Timer_Show, pack, TIMER_FLAG_NO_MAPCHANGE);
	pack.WriteCell(GetClientUserId(client));
	pack.WriteCell(tries);
}

public Action Timer_Show(Handle timer, DataPack pack)
{
	pack.Reset();
	int client = GetClientOfUserId(pack.ReadCell());
	int tries = pack.ReadCell();
	if (client == 0 || !IsClientInGame(client))
	{
		return Plugin_Stop;
	}

	if (!HasZone(Zone_Start, Track_Main) && tries < MAX_TRIES)
	{
		ShowLater(client, 5.0, tries + 1);
	}
	else
	{
		ShowZones(client);
	}
	return Plugin_Stop;
}

public Action Command_ZoneList(int client, int args)
{
	if (client != 0)
	{
		ShowZones(client);
	}
	return Plugin_Handled;
}

// Climb maps can use buttons instead of start and end zones. The timer's commands
// work with either.
bool HasZone(int type, int track)
{
	return Shavit_ZoneExists(type, track) || Shavit_IsKZMap(track);
}

void ShowZones(int client)
{
	char list[256], numbers[64];
	Shavit_GetChatStringsStruct(g_Chat);

	if (HasZone(Zone_Start, Track_Main))
	{
		AddToList(list, sizeof(list), "!r", "start");
	}
	if (HasZone(Zone_End, Track_Main))
	{
		AddToList(list, sizeof(list), "!end", "end");
	}

	bool bonuses[TRACKS_SIZE];
	for (int track = Track_Bonus; track <= Track_Bonus_Last; track++)
	{
		bonuses[track] = HasZone(Zone_Start, track);
	}
	int bonusCount = WriteNumbers("!b", bonuses, sizeof(bonuses), numbers, sizeof(numbers));
	if (bonusCount > 0)
	{
		AddToList(list, sizeof(list), numbers, bonusCount == 1 ? "bonus" : "bonuses");
	}

	bool stages[STAGE_LIMIT];
	for (int i = 0; i < Shavit_GetZoneCount(); i++)
	{
		zone_cache_t zone;
		Shavit_GetZone(i, zone);
		if (zone.iType == Zone_Stage && zone.iTrack == Track_Main && 0 <= zone.iData < STAGE_LIMIT)
		{
			stages[zone.iData] = true;
		}
	}
	int stageCount = WriteNumbers("!s", stages, sizeof(stages), numbers, sizeof(numbers));
	if (stageCount > 0)
	{
		AddToList(list, sizeof(list), numbers, stageCount == 1 ? "stage" : "stages");
	}

	if (bonusCount > 0)
	{
		AddToList(list, sizeof(list), "!m", "main map");
	}

	if (list[0] != '\0')
	{
		Shavit_PrintToChat(client, "This map: %s", list);
	}
	else if (CheckCommandAccess(client, "sm_zones", ADMFLAG_RCON))
	{
		Shavit_PrintToChat(client, "This map has no timer zones yet. Add them with %s!zones", g_Chat.sVariable);
	}
	else
	{
		Shavit_PrintToChat(client, "This map has no timer zones yet, so the timer won't start.");
	}
}

void AddToList(char[] list, int maxlen, const char[] command, const char[] what)
{
	Format(list, maxlen, "%s%s%s%s%s %s", list, list[0] == '\0' ? "" : ", ", g_Chat.sVariable, command, g_Chat.sText, what);
}

// Writes something like "!b 1, !b 2" or "!s 1 to !s 7", and returns how many
// numbers there are.
int WriteNumbers(const char[] command, const bool[] numbers, int size, char[] text, int maxlen)
{
	int count = 0, first = 0, last = 0, groups = 0;
	text[0] = '\0';
	for (int i = 0; i < size; i++)
	{
		if (!numbers[i])
		{
			continue;
		}
		int end = i;
		while (end + 1 < size && numbers[end + 1])
		{
			end++;
		}
		if (count == 0)
		{
			first = i;
		}
		last = end;
		count += end - i + 1;
		groups++;

		if (end == i)
		{
			Format(text, maxlen, "%s%s%s %d", text, groups == 1 ? "" : ", ", command, i);
		}
		else
		{
			Format(text, maxlen, "%s%s%s %d%s%s %d", text, groups == 1 ? "" : ", ", command, i, end == i + 1 ? ", " : " to ", command, end);
		}
		i = end;
	}
	if (groups > 4) // too many gaps to list
	{
		FormatEx(text, maxlen, "%s %d to %s %d", command, first, command, last);
	}
	return count;
}
