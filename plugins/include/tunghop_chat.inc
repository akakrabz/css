// Shared by tunghop_chat.sp and the timer plugins that build-plugins.sh patches.

#if defined _tunghop_chat_included
	#endinput
#endif
#define _tunghop_chat_included

// The longest chat message the game can send, including the end marker.
#define TUNGHOP_MAX_CHAT 253

// Colors every "tungHop" in a chat message.
native void TungHop_ColorName(char[] text, int maxlen);

// Gets a player's colored role and personal tag, to put before their name.
// Gradients use fewer colors if there isn't much room.
native void TungHop_GetTags(int client, char[] tags, int maxlen, int room);

stock void TungHop_MarkOptional()
{
	MarkNativeAsOptional("TungHop_ColorName");
	MarkNativeAsOptional("TungHop_GetTags");
}

// Safe to call when tunghop_chat isn't loaded.
stock void TungHop_TryColorName(char[] text, int maxlen)
{
	if (GetFeatureStatus(FeatureType_Native, "TungHop_ColorName") == FeatureStatus_Available)
	{
		TungHop_ColorName(text, maxlen);
	}
}

// Tags are added in two steps, because the timer replaces things like "&" and
// {name} in the layout. First swap {tags} for a character that players can't
// type, then swap that for the tags once the message is filled in.
stock void TungHop_MarkTags(char[] layout, int maxlen)
{
	ReplaceString(layout, maxlen, "{tags}", "\x0E");
}

stock void TungHop_AddTags(int client, char[] message, int maxlen)
{
	char tags[TUNGHOP_MAX_CHAT];
	if (GetFeatureStatus(FeatureType_Native, "TungHop_GetTags") == FeatureStatus_Available)
	{
		// Leave some room for coloring the server's name.
		TungHop_GetTags(client, tags, sizeof(tags), TUNGHOP_MAX_CHAT - 16 - strlen(message));
	}
	ReplaceStringEx(message, maxlen, "\x0E", tags);
}
