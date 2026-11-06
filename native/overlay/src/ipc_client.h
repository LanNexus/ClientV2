#pragma once
#include <string>

// IPC action queue shared between the overlay UI (producer) and the pipe
// client (consumer). Actions are short tokens: "join", "end", "mute".
namespace overlay {

// Queue an action to be sent to the LAN Nexus app over the pipe.
void QueueAction(const std::string& action);

// Pop the next queued action, or empty string if none.
std::string PopAction();

// Start the named-pipe client thread (idempotent).
void StartIpcClient();

// Signal the pipe client thread to stop.
void StopIpcClient();

}  // namespace overlay
