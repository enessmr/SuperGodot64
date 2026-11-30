#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <string>
#include <vector>
#include <cstdlib>
#include <cstring>
#ifdef _WIN32
#include <windows.h>
#else
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#include <fcntl.h>
#include <cerrno>
#endif
using namespace godot;
class SG64DiscordIPC : public RefCounted {
 GDCLASS(SG64DiscordIPC, RefCounted)
#ifdef _WIN32
 HANDLE channel = INVALID_HANDLE_VALUE;
#else
 int channel = -1;
#endif
 std::vector<uint8_t> pending;
 size_t sent = 0;
protected:
 static void _bind_methods() {
  ClassDB::bind_method(D_METHOD("connect_client"), &SG64DiscordIPC::connect_client);
  ClassDB::bind_method(D_METHOD("disconnect_client"), &SG64DiscordIPC::disconnect_client);
  ClassDB::bind_method(D_METHOD("send_bytes", "data"), &SG64DiscordIPC::send_bytes);
  ClassDB::bind_method(D_METHOD("poll_bytes"), &SG64DiscordIPC::poll_bytes);
  ClassDB::bind_method(D_METHOD("is_open"), &SG64DiscordIPC::is_open);
 }
public:
 bool is_open() const {
#ifdef _WIN32
  return channel != INVALID_HANDLE_VALUE;
#else
  return channel >= 0;
#endif
 }
 void disconnect_client() {
#ifdef _WIN32
  if (is_open()) CloseHandle(channel);
  channel = INVALID_HANDLE_VALUE;
#else
  if (is_open()) ::close(channel);
  channel = -1;
#endif
  pending.clear(); sent = 0;
 }
 bool connect_client() {
  disconnect_client();
#ifndef _WIN32
  std::vector<std::string> roots;
  for (auto key : {"XDG_RUNTIME_DIR", "TMPDIR", "TMP", "TEMP"}) {
   const char *v = std::getenv(key); if (v && *v) roots.emplace_back(v);
  }
  roots.emplace_back("/run/user/" + std::to_string(getuid()));
  roots.emplace_back("/tmp");
#endif
  for (int i=0; i<10; ++i) {
#ifdef _WIN32
   std::string path = "\\\\.\\pipe\\discord-ipc-" + std::to_string(i);
   channel = CreateFileA(path.c_str(), GENERIC_READ|GENERIC_WRITE, 0, nullptr, OPEN_EXISTING, 0, nullptr);
   if (is_open()) {
    DWORD mode=PIPE_NOWAIT;
    if(SetNamedPipeHandleState(channel,&mode,nullptr,nullptr)) return true;
    disconnect_client();
   }
#else
   for (const auto &root : roots) for (const auto &prefix : {"/discord-ipc-", "/app/com.discordapp.Discord/discord-ipc-"}) {
    std::string path = root + prefix + std::to_string(i);
    sockaddr_un addr{}; addr.sun_family=AF_UNIX;
    if (path.size() >= sizeof(addr.sun_path)) continue;
    std::memcpy(addr.sun_path,path.c_str(),path.size()+1);
    int fd=::socket(AF_UNIX,SOCK_STREAM|SOCK_CLOEXEC|SOCK_NONBLOCK,0); if(fd<0) continue;
    if (::connect(fd,reinterpret_cast<sockaddr*>(&addr),sizeof(addr))==0) {
     fcntl(fd,F_SETFL,fcntl(fd,F_GETFL)|O_NONBLOCK); channel=fd; return true;
    }
    ::close(fd);
   }
#endif
  }
  return false;
 }
 bool send_bytes(const PackedByteArray &data) {
  if (!is_open() || pending.size()+data.size()>1048576) return false;
  if (data.size()) pending.insert(pending.end(), data.ptr(), data.ptr()+data.size());
  flush(); return is_open();
 }
 void flush() {
  while(is_open() && sent<pending.size()) {
#ifdef _WIN32
   DWORD count=0;
   BOOL ok=WriteFile(channel,pending.data()+sent,DWORD(pending.size()-sent),&count,nullptr);
   if(!ok && (GetLastError()==ERROR_NO_DATA || GetLastError()==ERROR_PIPE_BUSY)) return;
   if(!ok) { disconnect_client(); return; }
   int n=int(count);
   if(n==0) return; // Nonblocking pipe has no write capacity yet.
#else
   int n=::send(channel,pending.data()+sent,pending.size()-sent,MSG_NOSIGNAL);
   if(n<0 && (errno==EAGAIN || errno==EWOULDBLOCK)) return;
   if(n<0 && errno==EINTR) continue;
#endif
   if(n<=0) { disconnect_client(); return; } sent+=n;
  }
  if(sent==pending.size()) { pending.clear(); sent=0; }
 }
 PackedByteArray poll_bytes() {
  flush(); PackedByteArray result; uint8_t buffer[65536];
  while(is_open()) {
#ifdef _WIN32
   DWORD available=0,nread=0;
   if(!PeekNamedPipe(channel,nullptr,0,nullptr,&available,nullptr)) { disconnect_client(); break; }
   if(!available) break;
   BOOL ok=ReadFile(channel,buffer,(available<DWORD(sizeof(buffer))?available:DWORD(sizeof(buffer))),&nread,nullptr);
   if(!ok && GetLastError()==ERROR_NO_DATA) break;
   if(!ok) { disconnect_client(); break; } int n=int(nread);
#else
   int n=::recv(channel,buffer,sizeof(buffer),0);
   if(n<0 && (errno==EAGAIN || errno==EWOULDBLOCK)) break;
   if(n<0 && errno==EINTR) continue;
#endif
   if(n<=0) { disconnect_client(); break; }
   int64_t offset=result.size(); result.resize(offset+n); std::memcpy(result.ptrw()+offset,buffer,n);
   if(result.size()>=1048576) break;
  }
  return result;
 }
 ~SG64DiscordIPC() { disconnect_client(); }
};
void initialize(ModuleInitializationLevel level) { if(level==MODULE_INITIALIZATION_LEVEL_SCENE) ClassDB::register_class<SG64DiscordIPC>(); }
void terminate(ModuleInitializationLevel) {}
extern "C" GDExtensionBool GDE_EXPORT sg64_discord_ipc_init(GDExtensionInterfaceGetProcAddress p, GDExtensionClassLibraryPtr l, GDExtensionInitialization *i) {
 GDExtensionBinding::InitObject init(p,l,i); init.register_initializer(initialize); init.register_terminator(terminate); init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE); return init.init();
}
