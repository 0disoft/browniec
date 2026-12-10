module tests::m2::worker_project_wire;

import project_manifest as manifest;
import source_snapshot as sources;
import worker_project_wire as wire;
import std::bytes as bytes;

fn void compare_frames(bool hosted){
    let ref u8[] raw=b"{\"schema\":\"brownie.project/0.3\",\"name\":\"project\",\"entry\":{\"module\":\"app\",\"function\":\"run\"},\"sources\":[{\"module\":\"app\",\"path\":\"app.brc\"}],\"requires\":[]}";
    let manifest::Project project=switch(manifest::parse(raw)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var sources::Builder builder=switch(sources::builder(4096,4096)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(sources::add(ref mut builder,b"app.brc",b"module app; pub fn i32 run(){return 77;}").is_ok);
    let sources::Snapshot snapshot=switch(sources::freeze(ref builder)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] catalog=if(hosted){b"{\"catalog\":1}"}else{b""};
    let ref u8[] policy=b"{\"policy\":1}";
    let ref u8[] run=b"{\"run\":1}";
    let u8[512] large=[127;512];
    var bytes::Buffer frame=bytes::empty();
    var wire::BatchLayout batch=wire::empty_batch();
    var usize row=0;
    while(row<5){
        let bool has_input=!hosted || row%2==1 || row==4;
        let ref u8[] payload=if(!has_input || row==4){b""}else if(row==1){ref large[..]}else{b"\x00\xff"};
        var u8[2] lengths=[0;2];
        let bytes::Buffer expected=switch(wire::pack(raw,ref project,ref snapshot,true,256,policy,run,catalog,
            has_input,payload,ref mut lengths[..])){case .ok(v):{v}case .err(_):{assert(false);return;}};
        assert(wire::pack_case(ref mut frame,ref mut batch,raw,ref project,ref snapshot,256,policy,run,catalog,has_input,payload).is_ok);
        assert(bytes::equal(bytes::view(ref frame),bytes::view(ref expected)));
        assert(bytes::equal(wire::batch_lengths(ref batch),ref lengths[..]));
        assert(!wire::pack_case(ref mut frame,ref mut batch,raw,ref project,ref snapshot,256,policy,run,catalog,false,b"x").is_ok);
        assert(bytes::equal(bytes::view(ref frame),bytes::view(ref expected)));
        row+=1;
    }
    var u8[2] reused_lengths=[0;2];
    let bytes::Buffer reused=switch(wire::pack_reused_start(raw,ref project,ref snapshot,256,policy,run,catalog,
        ref mut reused_lengths[..])){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var u8[2] start_lengths=[0;2];
    let bytes::Buffer start=switch(wire::pack(raw,ref project,ref snapshot,true,256,policy,run,catalog,!hosted,b"",
        ref mut start_lengths[..])){case .ok(v):{v}case .err(_):{assert(false);return;}};
    let ref u8[] framed=bytes::view(ref reused);
    assert(framed[0]==wire::batch_version());
    assert(bytes::equal(framed[1..],bytes::view(ref start)));
    assert(bytes::equal(ref reused_lengths[..],ref start_lengths[..]));
}

@test fn void case_payload_changes_preserve_the_exact_configured_and_host_frames(){
    compare_frames(false);
    compare_frames(true);
}

@test fn void wide_input_has_one_distinct_start_tag_and_only_wide_decode_admits_4097_bytes(){
    let ref u8[] raw=b"{\"schema\":\"brownie.project/0.3\",\"name\":\"project\",\"entry\":{\"module\":\"app\",\"function\":\"run\"},\"sources\":[{\"module\":\"app\",\"path\":\"app.brc\"},{\"module\":\"helper\",\"path\":\"h.brc\"}],\"requires\":[]}";
    let manifest::Project project=switch(manifest::parse(raw)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var sources::Builder builder=switch(sources::wide_builder(4096)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var bytes::Buffer payload=bytes::empty();
    assert(bytes::resize_zeroed(ref mut payload,4097).is_ok);
    assert(sources::record_wide(ref mut builder,ref payload,b"app.brc",4096).is_ok);
    assert(sources::record_wide(ref mut builder,ref payload,b"h.brc",1).is_ok);
    let sources::Snapshot snapshot=switch(sources::freeze_wide(ref builder,payload)){case .ok(v):{v}case .err(_):{assert(false);return;}};
    var u8[4] lengths=[0;4];
    var bytes::Buffer frame=switch(wire::pack_wide(raw,ref project,ref snapshot,256,b"{}",b"{}",b"\x00\xff",ref mut lengths[..])){
        case .ok(v):{v}case .err(_):{assert(false);return;}
    };
    let wire::Header header=switch(wire::header(bytes::view(ref frame))){case .ok(v):{v}case .err(_):{assert(false);return;}};
    assert(bytes::view(ref frame)[0]==11 && header.wide && header.has_input && header.run && header.catalog_end==header.run_end);
    assert(bytes::equal(bytes::view(ref frame)[header.input_start..],b"\x00\xff"));
    {
        let ref u8[] members=bytes::view(ref frame)[header.catalog_end..header.input_start];
        assert(!wire::unpack(members,ref project,false).is_ok);
        let sources::Snapshot decoded=switch(wire::unpack(members,ref project,true)){
            case .ok(v):{v}case .err(_):{assert(false);return;}
        };
        assert(sources::count(ref decoded)==2 && sources::snapshot_bytes(ref decoded)==4097);
        assert(switch(sources::name(ref decoded,1)){case .ok(v):{bytes::equal(v,b"helper")}case .err(_):{false}});
    }
    {
        let ref mut u8[] members=bytes::view_mut(ref mut frame)[header.catalog_end..header.input_start];
        members[0]=1;
        members[2]=0;
        assert(!wire::unpack(members,ref project,true).is_ok);
    }
}
