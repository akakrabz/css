// Skin menu for tungHop. Players type !skins to choose a player skin or a
// weapon skin. Everyone on the server sees them.
//
// The lists come from config/skins.txt (player skins) and
// config/weapon-skins.txt (weapon skins, managed by get-skins.py).
// Weapon skins also need the weaponmodels plugin.

#include <sourcemod>
#include <sdktools>
#include <clientprefs>
#undef REQUIRE_PLUGIN
#include <weaponmodels>

#pragma semicolon 1
#pragma newdecls required

#define PLAYER_LIST "configs/tunghop_skins.txt"
#define WEAPON_LIST "configs/tunghop_weapons.txt"
#define MAX_WEAPON_TYPES 32

public Plugin myinfo =
{
	name = "tungHop Skins",
	author = "tungHop",
	description = "Lets players pick player and weapon skins",
	version = "2.0",
	url = ""
};

enum struct PlayerSkin
{
	char name[64];
	char model[PLATFORM_MAX_PATH];
}

enum struct WeaponSkin
{
	char weapon[32];
	char id[32];
	char name[64];
	char view[PLATFORM_MAX_PATH];
	char world[PLATFORM_MAX_PATH];
	int index; // the weaponmodels plugin's number for this skin
}

ArrayList g_PlayerSkins;
Cookie g_PlayerCookie;
char g_PlayerChoice[MAXPLAYERS + 1][PLATFORM_MAX_PATH];

ArrayList g_WeaponSkins;
bool g_WeaponSkinsLoaded;
int g_WeaponTypes;
char g_WeaponType[MAX_WEAPON_TYPES][32];
Cookie g_WeaponCookie[MAX_WEAPON_TYPES];
char g_WeaponChoice[MAXPLAYERS + 1][MAX_WEAPON_TYPES][32];

public APLRes AskPluginLoad2(Handle myself, bool late, char[] error, int err_max)
{
	__pl_weaponmodels_SetNTVOptional();
	return APLRes_Success;
}

public void OnPluginStart()
{
	g_PlayerSkins = new ArrayList(sizeof(PlayerSkin));
	g_WeaponSkins = new ArrayList(sizeof(WeaponSkin));
	g_PlayerCookie = new Cookie("tunghop_skin", "Chosen player skin", CookieAccess_Private);

	RegConsoleCmd("sm_skins", Command_Skins, "Opens the skin menu.");
	RegConsoleCmd("sm_skin", Command_Skins, "Opens the skin menu.");
	RegConsoleCmd("sm_ws", Command_Skins, "Opens the skin menu.");
	HookEvent("player_spawn", Event_PlayerSpawn);
}

public void OnMapStart()
{
	LoadPlayerSkins();
	LoadWeaponSkins();

	for (int client = 1; client <= MaxClients; client++)
	{
		if (IsClientInGame(client) && AreClientCookiesCached(client))
		{
			OnClientCookiesCached(client);
		}
	}
}

public void OnClientDisconnect(int client)
{
	g_PlayerChoice[client][0] = '\0';
	for (int type = 0; type < MAX_WEAPON_TYPES; type++)
	{
		g_WeaponChoice[client][type][0] = '\0';
	}
}

public void OnClientCookiesCached(int client)
{
	g_PlayerCookie.Get(client, g_PlayerChoice[client], sizeof(g_PlayerChoice[]));
	for (int type = 0; type < g_WeaponTypes; type++)
	{
		g_WeaponCookie[type].Get(client, g_WeaponChoice[client][type], sizeof(g_WeaponChoice[][]));
	}
}

// --- Reading the lists ---

File OpenList(const char[] name)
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

// Reads the next line that isn't blank or a comment, and splits it at each "|".
int ReadRow(File file, char[][] parts, int maxParts, int partLength)
{
	char line[1024];
	while (file.ReadLine(line, sizeof(line)))
	{
		TrimString(line);
		if (line[0] == '\0' || strncmp(line, "//", 2) == 0)
		{
			continue;
		}

		int count = ExplodeString(line, "|", parts, maxParts, partLength);
		for (int i = 0; i < count && i < maxParts; i++)
		{
			TrimString(parts[i]);
		}
		return count;
	}
	return 0;
}

bool IsModel(const char[] path)
{
	int length = strlen(path);
	return length >= 12 && strncmp(path, "models/", 7) == 0 && StrEqual(path[length - 4], ".mdl") && FileExists(path, true);
}

// Each line is: Name | model | materials folder (optional)
void LoadPlayerSkins()
{
	g_PlayerSkins.Clear();
	File file = OpenList(PLAYER_LIST);
	if (file == null)
	{
		return;
	}

	int count;
	char parts[3][PLATFORM_MAX_PATH];
	while ((count = ReadRow(file, parts, sizeof(parts), sizeof(parts[]))) > 0)
	{
		if (count < 2 || !IsModel(parts[1]) || PrecacheModel(parts[1], true) == 0)
		{
			LogError("Skipped player skin \"%s\": its model isn't on the server", parts[0]);
			continue;
		}

		// Only custom skins exist as loose files. Players need to download those.
		if (FileExists(parts[1]))
		{
			AddModelDownloads(parts[1]);
			if (count > 2 && strncmp(parts[2], "materials/", 10) == 0)
			{
				int last = strlen(parts[2]) - 1;
				if (parts[2][last] == '/')
				{
					parts[2][last] = '\0';
				}
				AddFolderDownloads(parts[2]);
			}
		}

		PlayerSkin skin;
		strcopy(skin.name, sizeof(skin.name), parts[0]);
		strcopy(skin.model, sizeof(skin.model), parts[1]);
		g_PlayerSkins.PushArray(skin);
	}
	delete file;
}

// Each line is: weapon | ID | Name | first-person model | world model or "-"
void LoadWeaponSkins()
{
	if (GetFeatureStatus(FeatureType_Native, "WeaponModels_AddWeaponByClassName") != FeatureStatus_Available)
	{
		return;
	}

	WeaponSkin skin;
	if (!g_WeaponSkinsLoaded)
	{
		// The weaponmodels plugin keeps its list between maps, so add skins once.
		g_WeaponSkinsLoaded = true;
		File file = OpenList(WEAPON_LIST);
		if (file == null)
		{
			return;
		}

		int count;
		char parts[5][PLATFORM_MAX_PATH];
		while ((count = ReadRow(file, parts, sizeof(parts), sizeof(parts[]))) > 0)
		{
			if (count < 5 || strncmp(parts[0], "weapon_", 7) != 0 || !IsModel(parts[3]))
			{
				LogError("Skipped weapon skin \"%s\": its model isn't on the server", parts[count > 2 ? 2 : 0]);
				continue;
			}
			if (GetWeaponType(parts[0], true) == -1)
			{
				LogError("Skipped weapon skin \"%s\": too many kinds of weapon", parts[2]);
				continue;
			}

			strcopy(skin.weapon, sizeof(skin.weapon), parts[0]);
			strcopy(skin.id, sizeof(skin.id), parts[1]);
			strcopy(skin.name, sizeof(skin.name), parts[2]);
			strcopy(skin.view, sizeof(skin.view), parts[3]);
			strcopy(skin.world, sizeof(skin.world), IsModel(parts[4]) ? parts[4] : "");
			skin.index = WeaponModels_AddWeaponByClassName(skin.weapon, skin.view, skin.world, OnWeaponSelected);
			if (skin.index == -1)
			{
				LogError("Skipped weapon skin \"%s\": the limit is 50 weapon skins", skin.name);
				continue;
			}
			g_WeaponSkins.PushArray(skin);
		}
		delete file;
	}

	for (int i = 0; i < g_WeaponSkins.Length; i++)
	{
		g_WeaponSkins.GetArray(i, skin);
		char folder[PLATFORM_MAX_PATH];
		FormatEx(folder, sizeof(folder), "models/tunghop/%s", skin.id);
		AddFolderDownloads(folder);
		FormatEx(folder, sizeof(folder), "materials/models/tunghop/%s", skin.id);
		AddFolderDownloads(folder);
	}
}

int GetWeaponType(const char[] weapon, bool create = false)
{
	for (int type = 0; type < g_WeaponTypes; type++)
	{
		if (StrEqual(g_WeaponType[type], weapon))
		{
			return type;
		}
	}
	if (!create || g_WeaponTypes >= MAX_WEAPON_TYPES)
	{
		return -1;
	}

	strcopy(g_WeaponType[g_WeaponTypes], sizeof(g_WeaponType[]), weapon);
	char name[48];
	FormatEx(name, sizeof(name), "tunghop_%s", weapon);
	g_WeaponCookie[g_WeaponTypes] = new Cookie(name, "Chosen weapon skin", CookieAccess_Private);
	return g_WeaponTypes++;
}

void AddModelDownloads(const char[] model)
{
	static const char extensions[][] = { ".mdl", ".vvd", ".phy", ".ani", ".vtx", ".sw.vtx", ".dx80.vtx", ".dx90.vtx" };

	char base[PLATFORM_MAX_PATH];
	strcopy(base, sizeof(base), model);
	base[strlen(base) - 4] = '\0';

	char path[PLATFORM_MAX_PATH];
	for (int i = 0; i < sizeof(extensions); i++)
	{
		FormatEx(path, sizeof(path), "%s%s", base, extensions[i]);
		if (FileExists(path))
		{
			AddFileToDownloadsTable(path);
		}
	}
}

void AddFolderDownloads(const char[] folder)
{
	DirectoryListing dir = OpenDirectory(folder);
	if (dir == null)
	{
		return;
	}

	char name[PLATFORM_MAX_PATH], path[PLATFORM_MAX_PATH];
	FileType type;
	while (dir.GetNext(name, sizeof(name), type))
	{
		if (StrEqual(name, ".") || StrEqual(name, ".."))
		{
			continue;
		}

		FormatEx(path, sizeof(path), "%s/%s", folder, name);
		if (type == FileType_Directory)
		{
			AddFolderDownloads(path);
		}
		else if (type == FileType_File)
		{
			AddFileToDownloadsTable(path);
		}
	}
	delete dir;
}

// --- Menus ---

public Action Command_Skins(int client, int args)
{
	if (client == 0)
	{
		ReplyToCommand(client, "This command only works in game.");
		return Plugin_Handled;
	}

	Menu menu = new Menu(MenuHandler_Main);
	menu.SetTitle("Skins\n ");
	for (int type = 0; type < g_WeaponTypes; type++)
	{
		char name[32];
		GetWeaponName(g_WeaponType[type], name, sizeof(name));
		menu.AddItem(g_WeaponType[type], name);
	}
	menu.AddItem("player", "Player");
	menu.Display(client, MENU_TIME_FOREVER);
	return Plugin_Handled;
}

// "weapon_knife" becomes "Knife" and "weapon_ak47" becomes "AK47".
void GetWeaponName(const char[] weapon, char[] name, int length)
{
	strcopy(name, length, weapon[7]);
	bool code = strlen(name) <= 3;
	for (int i = 0; name[i] != '\0'; i++)
	{
		code = code || IsCharNumeric(name[i]);
	}
	for (int i = 0; name[i] != '\0' && (code || i == 0); i++)
	{
		name[i] = CharToUpper(name[i]);
	}
}

public int MenuHandler_Main(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select)
	{
		char weapon[32];
		menu.GetItem(item, weapon, sizeof(weapon));
		if (StrEqual(weapon, "player"))
		{
			ShowPlayerSkins(client);
		}
		else
		{
			ShowWeaponSkins(client, GetWeaponType(weapon));
		}
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

void ShowWeaponSkins(int client, int type)
{
	char title[32];
	GetWeaponName(g_WeaponType[type], title, sizeof(title));
	Menu menu = new Menu(MenuHandler_Weapon);
	menu.SetTitle("%s skins\n ", title);
	menu.ExitBackButton = true;

	// Each item's value is "weapon|skin ID", with no ID for the normal look.
	char value[72];
	FormatEx(value, sizeof(value), "%s|", g_WeaponType[type]);
	menu.AddItem(value, "Default", g_WeaponChoice[client][type][0] == '\0' ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);

	WeaponSkin skin;
	for (int i = 0; i < g_WeaponSkins.Length; i++)
	{
		g_WeaponSkins.GetArray(i, skin);
		if (StrEqual(skin.weapon, g_WeaponType[type]))
		{
			FormatEx(value, sizeof(value), "%s|%s", skin.weapon, skin.id);
			menu.AddItem(value, skin.name, StrEqual(skin.id, g_WeaponChoice[client][type]) ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
		}
	}
	menu.Display(client, MENU_TIME_FOREVER);
}

public int MenuHandler_Weapon(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select)
	{
		char value[72], name[64], parts[2][32];
		menu.GetItem(item, value, sizeof(value), _, name, sizeof(name));
		ExplodeString(value, "|", parts, sizeof(parts), sizeof(parts[]));

		int type = GetWeaponType(parts[0]);
		strcopy(g_WeaponChoice[client][type], sizeof(g_WeaponChoice[][]), parts[1]);
		g_WeaponCookie[type].Set(client, parts[1]);
		PrintToChat(client, "[SM] %s selected. Switch weapons to see it.", name);
		ShowWeaponSkins(client, type);
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
	{
		Command_Skins(client, 0);
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

void ShowPlayerSkins(int client)
{
	Menu menu = new Menu(MenuHandler_Player);
	menu.SetTitle("Player skins\n ");
	menu.ExitBackButton = true;
	menu.AddItem("", "Default", g_PlayerChoice[client][0] == '\0' ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);

	PlayerSkin skin;
	for (int i = 0; i < g_PlayerSkins.Length; i++)
	{
		g_PlayerSkins.GetArray(i, skin);
		menu.AddItem(skin.model, skin.name, StrEqual(skin.model, g_PlayerChoice[client]) ? ITEMDRAW_DISABLED : ITEMDRAW_DEFAULT);
	}
	menu.Display(client, MENU_TIME_FOREVER);
}

public int MenuHandler_Player(Menu menu, MenuAction action, int client, int item)
{
	if (action == MenuAction_Select)
	{
		char name[64];
		menu.GetItem(item, g_PlayerChoice[client], sizeof(g_PlayerChoice[]), _, name, sizeof(name));
		g_PlayerCookie.Set(client, g_PlayerChoice[client]);

		if (g_PlayerChoice[client][0] == '\0')
		{
			PrintToChat(client, "[SM] Your normal skin comes back next time you spawn.");
		}
		else
		{
			ApplyPlayerSkin(client);
			PrintToChat(client, "[SM] Skin set to %s.", name);
		}
	}
	else if (action == MenuAction_Cancel && item == MenuCancel_ExitBack)
	{
		Command_Skins(client, 0);
	}
	else if (action == MenuAction_End)
	{
		delete menu;
	}
	return 0;
}

// --- Applying skins ---

// The weaponmodels plugin asks this for each skin when a player switches weapon.
public bool OnWeaponSelected(int index, int client, int weapon, const char[] className, int itemDefIndex)
{
	if (IsFakeClient(client))
	{
		return false;
	}

	WeaponSkin skin;
	for (int i = 0; i < g_WeaponSkins.Length; i++)
	{
		g_WeaponSkins.GetArray(i, skin);
		if (skin.index == index)
		{
			int type = GetWeaponType(skin.weapon);
			return type != -1 && StrEqual(g_WeaponChoice[client][type], skin.id);
		}
	}
	return false;
}

public void Event_PlayerSpawn(Event event, const char[] name, bool dontBroadcast)
{
	// The game sets its own model during spawn, so wait one frame.
	RequestFrame(Frame_ApplyPlayerSkin, event.GetInt("userid"));
}

void Frame_ApplyPlayerSkin(int userid)
{
	int client = GetClientOfUserId(userid);
	if (client != 0)
	{
		ApplyPlayerSkin(client);
	}
}

void ApplyPlayerSkin(int client)
{
	if (g_PlayerChoice[client][0] == '\0' || !IsClientInGame(client) || IsFakeClient(client)
		|| !IsPlayerAlive(client) || GetClientTeam(client) < 2)
	{
		return;
	}

	// Only use skins that loaded on this map. Setting any other model would crash the server.
	PlayerSkin skin;
	for (int i = 0; i < g_PlayerSkins.Length; i++)
	{
		g_PlayerSkins.GetArray(i, skin);
		if (StrEqual(skin.model, g_PlayerChoice[client]))
		{
			SetEntityModel(client, skin.model);
			return;
		}
	}
}
