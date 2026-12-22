/* A thin layer over rcheevos' rc_client for the port (qol/retroachievements.odin).
 *
 * Every rc_client call runs on the game's thread. The server calls rc_client
 * makes are queued here; the port takes each (ra_request_next), performs it
 * over HTTP on a worker thread, and hands the answer back on the game's
 * thread (ra_request_done), which runs rc_client's callback. Events worth
 * showing (logged in, game loaded, achievement unlocked, errors) are queued
 * as text for the port's on-screen messages (ra_message_next).
 *
 * Memory reads go to the port's read callback, in rcheevos' PlayStation map
 * (0x000000..0x1fffff main RAM, 0x200000..0x2003ff the scratchpad). */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "rcheevos/include/rc_client.h"
#include "rcheevos/include/rc_consoles.h"
#include "rcheevos/include/rc_hash.h"

typedef unsigned int (*ra_read_fn)(unsigned int address, unsigned char* buffer, unsigned int num_bytes);

#define RA_REQUESTS 32
#define RA_MESSAGES 16
#define RA_MESSAGE_LEN 256

typedef struct {
	int used;
	int id;
	char* url;
	char* post;
	char* content_type;
	rc_client_server_callback_t callback;
	void* callback_data;
} ra_request;

static rc_client_t* ra_client;
static ra_read_fn ra_read;
static ra_request ra_requests[RA_REQUESTS];
static int ra_next_id = 1;
static char ra_messages[RA_MESSAGES][RA_MESSAGE_LEN];
static int ra_message_head, ra_message_count;
static int ra_logged_in, ra_game_loaded;

static char* ra_strdup(const char* s) {
	size_t n;
	char* d;
	if (!s) return NULL;
	n = strlen(s) + 1;
	d = (char*)malloc(n);
	if (d) memcpy(d, s, n);
	return d;
}

static void ra_message(const char* fmt, const char* a, const char* b) {
	int at;
	if (ra_message_count == RA_MESSAGES) {
		ra_message_head = (ra_message_head + 1) % RA_MESSAGES;
		ra_message_count--;
	}
	at = (ra_message_head + ra_message_count) % RA_MESSAGES;
	snprintf(ra_messages[at], RA_MESSAGE_LEN, fmt, a ? a : "", b ? b : "");
	ra_message_count++;
}

static uint32_t RC_CCONV ra_read_memory(uint32_t address, uint8_t* buffer, uint32_t num_bytes, rc_client_t* client) {
	(void)client;
	return ra_read ? ra_read(address, buffer, num_bytes) : 0;
}

static void RC_CCONV ra_server_call(const rc_api_request_t* request, rc_client_server_callback_t callback, void* callback_data, rc_client_t* client) {
	int i;
	rc_api_server_response_t none;
	(void)client;
	for (i = 0; i < RA_REQUESTS; i++) {
		ra_request* r = &ra_requests[i];
		if (r->used) continue;
		r->used = 1;
		r->id = ra_next_id++;
		r->url = ra_strdup(request->url);
		r->post = ra_strdup(request->post_data);
		r->content_type = ra_strdup(request->content_type);
		r->callback = callback;
		r->callback_data = callback_data;
		return;
	}
	memset(&none, 0, sizeof(none));
	none.http_status_code = RC_API_SERVER_RESPONSE_CLIENT_ERROR;
	callback(&none, callback_data);
}

static void RC_CCONV ra_log(const char* message, const rc_client_t* client) {
	(void)client;
	fprintf(stderr, "retroachievements: %s\n", message);
}

static void RC_CCONV ra_event(const rc_client_event_t* event, rc_client_t* client) {
	(void)client;
	switch (event->type) {
	case RC_CLIENT_EVENT_ACHIEVEMENT_TRIGGERED:
		ra_message("Conquista: %s - %s", event->achievement->title, event->achievement->description);
		break;
	case RC_CLIENT_EVENT_GAME_COMPLETED:
		ra_message("Jogo dominado!%s%s", NULL, NULL);
		break;
	case RC_CLIENT_EVENT_SERVER_ERROR:
		ra_message("RetroAchievements: erro do servidor (%s) %s", event->server_error->api, event->server_error->error_message);
		break;
	case RC_CLIENT_EVENT_DISCONNECTED:
		ra_message("RetroAchievements: sem conexao; desbloqueios guardados%s%s", NULL, NULL);
		break;
	case RC_CLIENT_EVENT_RECONNECTED:
		ra_message("RetroAchievements: reconectado%s%s", NULL, NULL);
		break;
	default:
		break;
	}
}

int ra_init(ra_read_fn read, const char* user_agent_unused) {
	(void)user_agent_unused;
	if (ra_client) return 1;
	ra_read = read;
	ra_client = rc_client_create(ra_read_memory, ra_server_call);
	if (!ra_client) return 0;
	rc_client_enable_logging(ra_client, RC_CLIENT_LOG_LEVEL_WARN, ra_log);
	rc_client_set_event_handler(ra_client, ra_event);
	/* Not a validated client: hardcore stays off (the server would turn it
	 * into softcore anyway). */
	rc_client_set_hardcore_enabled(ra_client, 0);
	rc_hash_init_default_cdreader();
	return 1;
}

static void RC_CCONV ra_login_done(int result, const char* error_message, rc_client_t* client, void* userdata) {
	const rc_client_user_t* user;
	(void)userdata;
	if (result != RC_OK) {
		ra_message("RetroAchievements: login falhou (%s)%s", error_message, NULL);
		return;
	}
	ra_logged_in = 1;
	user = rc_client_get_user_info(client);
	ra_message("RetroAchievements: conectado como %s%s", user ? user->display_name : "?", NULL);
}

void ra_login_password(const char* user, const char* password) {
	if (ra_client) rc_client_begin_login_with_password(ra_client, user, password, ra_login_done, NULL);
}

void ra_login_token(const char* user, const char* token) {
	if (ra_client) rc_client_begin_login_with_token(ra_client, user, token, ra_login_done, NULL);
}

/* The token for a later login without the password (after a login). */
const char* ra_user_token(void) {
	const rc_client_user_t* user = ra_client ? rc_client_get_user_info(ra_client) : NULL;
	return user ? user->token : NULL;
}

static void RC_CCONV ra_load_done(int result, const char* error_message, rc_client_t* client, void* userdata) {
	const rc_client_game_t* game;
	rc_client_user_game_summary_t summary;
	char counts[64];
	(void)userdata;
	if (result != RC_OK) {
		ra_message("RetroAchievements: jogo nao carregado (%s)%s", error_message, NULL);
		return;
	}
	ra_game_loaded = 1;
	game = rc_client_get_game_info(client);
	rc_client_get_user_game_summary(client, &summary);
	snprintf(counts, sizeof(counts), " - %u de %u conquistas", summary.num_unlocked_achievements, summary.num_core_achievements);
	ra_message("RetroAchievements: %s%s", game ? game->title : "?", counts);
}

/* Identify the game by its disc (a .cue or .bin path) and load it. */
void ra_load_game(const char* disc_path) {
	if (ra_client) rc_client_begin_identify_and_load_game(ra_client, RC_CONSOLE_PLAYSTATION, disc_path, NULL, 0, ra_load_done, NULL);
}

/* Load the game by its RetroAchievements hash. */
void ra_load_game_hash(const char* hash) {
	if (ra_client) rc_client_begin_load_game(ra_client, hash, ra_load_done, NULL);
}

/* Once per emulated frame, on the game's thread. */
void ra_frame(void) {
	if (ra_client && ra_game_loaded) rc_client_do_frame(ra_client);
	else if (ra_client) rc_client_idle(ra_client);
}

/* Keep the connection's work going without checking achievements. */
void ra_idle(void) {
	if (ra_client) rc_client_idle(ra_client);
}

/* The next queued server call: its id (0 none) and its parts, owned here
 * until ra_request_done. */
int ra_request_next(int after, const char** url, const char** post, const char** content_type) {
	int i, best = -1;
	for (i = 0; i < RA_REQUESTS; i++) {
		if (ra_requests[i].used && ra_requests[i].id > after && (best < 0 || ra_requests[i].id < ra_requests[best].id)) best = i;
	}
	if (best < 0) return 0;
	*url = ra_requests[best].url;
	*post = ra_requests[best].post;
	*content_type = ra_requests[best].content_type;
	return ra_requests[best].id;
}

/* Server call `id` answered: run rc_client's callback (game's thread). */
void ra_request_done(int id, const char* body, unsigned int body_length, int http_status) {
	int i;
	for (i = 0; i < RA_REQUESTS; i++) {
		ra_request* r = &ra_requests[i];
		rc_api_server_response_t response;
		if (!r->used || r->id != id) continue;
		memset(&response, 0, sizeof(response));
		response.body = body;
		response.body_length = body_length;
		response.http_status_code = http_status;
		r->callback(&response, r->callback_data);
		free(r->url);
		free(r->post);
		free(r->content_type);
		memset(r, 0, sizeof(*r));
		return;
	}
}

/* The oldest queued message, copied into buf; 0 when none. */
int ra_message_next(char* buf, int size) {
	if (ra_message_count == 0 || size <= 0) return 0;
	snprintf(buf, (size_t)size, "%s", ra_messages[ra_message_head]);
	ra_message_head = (ra_message_head + 1) % RA_MESSAGES;
	ra_message_count--;
	return 1;
}

int ra_logged(void) { return ra_logged_in; }
int ra_loaded(void) { return ra_game_loaded; }

void ra_shutdown(void) {
	if (ra_client) rc_client_destroy(ra_client);
	ra_client = NULL;
}
