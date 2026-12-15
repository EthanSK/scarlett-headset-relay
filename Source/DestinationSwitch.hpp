// Shared real stream-switch transaction; old output is restored only after an explicit failed change. — GPT-6.1 Sol
#pragma once
#include <string>
#include <exception>
struct DestinationSwitchResult {bool switched=false,recovered=false;std::string error;};
template<class Stop,class Start,class Restore> DestinationSwitchResult switchDestinationStream(Stop stop,Start start,Restore restore) {
    stop();
    try{start();return {true,false,{}};}catch(const std::exception& e){
        std::string error=e.what();stop();
        try{restore();return {false,true,error};}catch(const std::exception& previous){stop();return {false,false,error+" Previous connection could not be restored: "+previous.what()};}
    }
}
