<?php
declare(strict_types=1);
require __DIR__ . '/../public/lib/schema.php';
final class WorldEventReportRouteResponse extends RuntimeException {
  public function __construct(public array $payload, public int $status = 200) { parent::__construct('Captured BEN Trust response.'); }
}
$GLOBALS['world_event_report_test_user']=0;
function ben_require_user_id(PDO $pdo): int { $id=(int)($GLOBALS['world_event_report_test_user']??0); if($id<=0)throw new DomainException('Oturum gerekli.',401); return $id; }
function ben_enforce_rate_limit(PDO $pdo,string $bucket,int $limit,int $window): void {}
function ben_error(string $message,int $status=400,?string $code=null): void { throw new WorldEventReportRouteResponse(['ok'=>false,'message'=>$message,'code'=>$code],$status); }
function ben_ok(array $payload=[]): void { throw new WorldEventReportRouteResponse(['ok'=>true]+$payload,200); }
require __DIR__ . '/../modules/trust/routes.php';
function expect_world_event_report(bool $condition,string $message): void { if(!$condition)throw new RuntimeException($message); }
function expect_world_event_report_error(callable $action,int $status,string $message): void {
  try { $action(); } catch(WorldEventReportRouteResponse $response) {
    if($response->status!==$status)throw new RuntimeException($message.' (unexpected status '.$response->status.')');
    return;
  }
  throw new RuntimeException($message.' (no response)');
}
$pdo=new PDO('sqlite::memory:');
$pdo->setAttribute(PDO::ATTR_ERRMODE,PDO::ERRMODE_EXCEPTION);
$pdo->setAttribute(PDO::ATTR_DEFAULT_FETCH_MODE,PDO::FETCH_ASSOC);
ben_migrate($pdo);
$insertUser=$pdo->prepare('INSERT INTO users(username,email,password_hash) VALUES(?,?,?)');
$users=[];
foreach(['reporter','event-owner','message-author'] as $name){$insertUser->execute([$name,$name.'@example.test','hash']);$users[$name]=(int)$pdo->lastInsertId();}
$event=$pdo->prepare("INSERT INTO world_events(organizer_id,title,description,category,location_name,latitude,longitude,starts_at,ends_at,status) VALUES(?,?,?,?,?,?,?,?,?,'active')");
$event->execute([$users['event-owner'],'Test World event','Description','meetup','Moda',40.98,29.02,gmdate('Y-m-d H:i:s',time()+86400),gmdate('Y-m-d H:i:s',time()+90000)]);
$eventId=(int)$pdo->lastInsertId();
$message=$pdo->prepare('INSERT INTO world_event_chat_messages(event_id,user_id,body) VALUES(?,?,?)');
$message->execute([$eventId,$users['message-author'],'See you there.']);
$messageId=(int)$pdo->lastInsertId();
$GLOBALS['world_event_report_test_user']=$users['reporter'];
foreach([['world_event',$eventId],['world_event_chat_message',$messageId]] as [$type,$targetId]){
  try {
    ben_dispatch_trust_routes($pdo,'reports','POST',['target_type'=>$type,'target_id'=>$targetId,'reason'=>'other','details'=>'Test report'],[]);
    throw new RuntimeException('Report route returned without a response.');
  } catch(WorldEventReportRouteResponse $response) {
    expect_world_event_report($response->status===200&&($response->payload['ok']??false)===true&&(int)($response->payload['report_id']??0)>0,'A valid World report was rejected.');
  }
}
$GLOBALS['world_event_report_test_user']=$users['event-owner'];
expect_world_event_report_error(fn()=>ben_dispatch_trust_routes($pdo,'reports','POST',['target_type'=>'world_event','target_id'=>$eventId,'reason'=>'other'],[]),422,'An organizer reported their own event.');
$GLOBALS['world_event_report_test_user']=$users['message-author'];
expect_world_event_report_error(fn()=>ben_dispatch_trust_routes($pdo,'reports','POST',['target_type'=>'world_event_chat_message','target_id'=>$messageId,'reason'=>'other'],[]),422,'A message author reported their own message.');
$GLOBALS['world_event_report_test_user']=$users['reporter'];
expect_world_event_report_error(fn()=>ben_dispatch_trust_routes($pdo,'reports','POST',['target_type'=>'world_event','target_id'=>999999,'reason'=>'other'],[]),404,'A missing event was reported.');
echo "BEN Trust World Event and chat-message reporting checks passed.\n";
