// Stands in for the MultiColors library that the admin command plugins use.
// It sends their messages the normal way, so tunghop_chat styles them like
// every other server message. build-plugins.sh removes their own color tags.

#if defined _multicolors_included
	#endinput
#endif
#define _multicolors_included

#define CPrintToChat PrintToChat
#define CPrintToServer PrintToServer
#define CReplyToCommand ReplyToCommand
#define CShowActivity2 ShowActivity2
