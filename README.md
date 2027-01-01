# cJunosEvolvedのsFlowとGrafanaのSankey diagramでVXLANトラフィックを可視化する

cJunosEvolvedが中継するVXLANトラフィックをsFlowでサンプリングし、Grafanaで **Source VTEP → VNI → Destination VTEP** の順に表示します。Sankey diagramの線の太さは推定帯域（bps）を表します。

![image.png](https://qiita-image-store.s3.ap-northeast-1.amazonaws.com/0/3043279/55dfe5fc-cc3b-423f-a70b-b7c69d17c935.png)

TelegrafがsFlowからVTEPとVNIを取り出し、Prometheusが集計結果を収集します。検証用のトラフィックはBNG Blasterで生成します。

詳しくはこちらをご確認ください。

https://qiita.com/k-maki/items/a0273d74704d2678f0b9

## 1. 起動前の準備

UbuntuホストにDockerとcontainerlabをインストールし、KVMを利用できる状態にしておきます。以降のコマンドは、特に記載がなければリポジトリ直下で実行します。

### cJunosEvolvedのイメージ

[Juniperのダウンロードサイト](https://support.juniper.net/support/downloads/?p=cjunos-evolved)でcJunosEvolvedの「Container」から「Docker Tarball - AMD64」を選択します。ダウンロードしたファイルをUbuntuホストにコピーし、保存先で以下を実行します。

```bash
sudo docker image load -i cJunosEvolved-26.2R1.7-EVO.tar.gz
sudo docker image ls cjunosevolved
```

ファイル名は実際に取得したものに合わせてください。[topology.clab.yml](topology.clab.yml)では `image-pull-policy: Never` を指定しているため、起動前に `cjunosevolved:26.2R1.7-EVO` がローカルにあることを確認します。

### ネットワークとアクセス先

別のPCからは、以下の `<UbuntuホストIP>` をUbuntuホストのLAN側IPアドレスに置き換えてアクセスします。

| サービス | アクセス先 | 用途 |
| --- | --- | --- |
| BNG Blaster | `http://<UbuntuホストIP>:8001/` | 送信開始・停止、送受信状況の確認 |
| Grafana | `http://<UbuntuホストIP>:3000/` | Sankey diagramと通信一覧の表示 |
| Prometheus | `http://<UbuntuホストIP>:9090/targets` | メトリクスの収集状態の確認 |

- 管理ネットワーク `clab-mgmt`（`172.20.20.0/24`）が既存のネットワークと競合しないことを確認してください。
- 初回起動時にコンテナイメージとGrafanaのプラグインを取得するため、インターネット接続が必要です。
- 同名のラボ `cjunosevo-rr` は同時に起動できません。既存のラボを作り直す場合は、必要なデータを先に保存してください。

> **検証環境向けの設定です。** ポート8001、3000、9090へのアクセスは信頼できる検証LANに限定してください。Grafanaのパスワードは起動前に `topology.clab.yml` の `GF_SECURITY_ADMIN_PASSWORD` で変更できます。

## 2. ラボを起動する

```bash
sudo containerlab deploy
```

5台のコンテナが起動したら、Junosの起動完了を待ちます。[Junosの初期設定](junos/cjunosevo-rr-sflow.cfg)は起動時に読み込まれます。

UbuntuホストからJunosのCLIを開きます。

```bash
sudo docker exec -it clab-cjunosevo-rr-cjunosevo-rr cli
```

sFlowの送信先と、管理ネットワーク経由でTelegrafに到達できることを確認します。次の手順でBGPの状態を確認するので、CLIは開いたままにします。

```junos
show configuration protocols sflow
show route table mgmt_junos.inet.0 172.20.20.20
ping 172.20.20.20 routing-instance mgmt_junos count 3
```

## 3. BNG Blasterからトラフィックを流す

1. BNG BlasterのWeb UIを開き、**Test Instances** で `evpn_test` を選択します。
2. **Start** を押します。BGPの接続が始まります。この時点では試験トラフィックは流れません。
3. JunosのCLIで以下を実行し、20ピアが確立してEVPN経路を受信していることを確認します。

   ```junos
   show bgp summary
   show route table bgp.evpn.0
   ```

4. BNG Blasterの **Commands** で `stream-start` を引数なしで実行します。
5. **Streams** で各フローのTXとRXが増えていることを確認します。

送信元VTEP 10個、宛先VTEP 10個、VNI 6個を組み合わせた20フローを合計1,100 ppsで送信します。各フローの設定値は [streams.csv](bngblaster/streams.csv) で確認できます。

[config.json](bngblaster/config.json) は読み取り専用でマウントされるため、APIでのテスト登録は不要です。設定を変更する場合はホスト側で編集し、ファイルを置き換えた場合は再デプロイしてください。

## 4. GrafanaでSankey diagramを確認する

Grafanaにログインします。初期設定はユーザー名 `admin`、パスワード `admin123` です。起動前に変更した場合は変更後の値を使用してください。

起動時にBusiness Charts 7.3.0をインストールし、[ダッシュボード](grafana/vxlan-sflow-sankey.json)を1つ登録します。ホームに **VXLAN | VNI・VTEP** が表示されるので、JSONの手動インポートは不要です。

### VNI 5100の通信を確認する例

1. **Source VTEP → VNI → Destination VTEP** のパネルを開きます。
2. 上部の `vni` で `5100` を選択します。
3. さらに `src_vtep` で `10.0.1.7` を選択します。今回の設定では、宛先が `10.0.2.3` のフローが1本残ります。
4. 線にマウスを合わせて推定帯域を確認します。送信元・VNI・宛先の組み合わせは **VNI 別の通信一覧** でも確認できます。

このフローの送信設定は100 ppsです。Sankey diagramには、sFlowが報告したVXLANカプセル化後のフレーム長から推定した帯域を **bps** で表示します。

既定の表示範囲は直近15分、平均区間は2分、更新間隔は10秒です。サンプリング率が1/100のため、特に低レートのフローは短時間の推定値が変動します。まずは2分程度流してから確認してください。

## 5. 送信を停止してラボを終了する

BNG Blasterの **Commands** で `stream-stop` を引数なしで実行すると、BGPを維持したまま全フローの送信を停止できます。再開する場合は `stream-start` を実行します。

検証を終了するときは、必要なグラフを保存してから `evpn_test` の **Stop** を押します。JunosのCLIを `exit` で抜け、Ubuntuホストで以下を実行します。

```bash
sudo containerlab destroy -t topology.clab.yml
```

監視データは永続化していません。環境変数やマウントを変更した場合は、コンテナの再起動だけでは反映されないため、設定変更後にラボを作り直してください。

## 6. グラフが表示されない場合

ラボの起動中に、以下の順で確認します。

| 確認箇所 | 確認する内容 |
| --- | --- |
| BNG Blaster | StreamsのTXとRXが増えているか |
| cJunosEvolved | sFlowの送信先が `172.20.20.20:6343/UDP` で、`mgmt_junos` 経由で到達できるか |
| Telegraf | 下記のコマンドで `vxlan_` から始まるカウンタが増えているか |
| Prometheus | Targetsで `172.20.20.20:9273` が **UP** になっているか |
| Grafana | データソースが正しいか。sFlow Agent、送信元、宛先、VNIの絞り込みをAllに戻すと表示されるか |

### Telegrafのログとメトリクス

```bash
sudo docker logs --tail 20 clab-cjunosevo-rr-telegraf
curl -fsS http://172.20.20.20:9273/metrics | grep '^vxlan_'
```

サンプルごとのJSONログは無効にしています。受信状況はメトリクスの増加で確認してください。

### PrometheusでVTEP・VNI別の推定帯域を確認する

```bash
curl -fsSG http://127.0.0.1:9090/api/v1/query \
  --data-urlencode 'query=sum by (src_vtep,dst_vtep,vni) (rate(vxlan_bytes_total[2m])) * 8'
```

Prometheusは5秒間隔で収集します。最初のサンプルが届いた後、同じ系列で2回以上の収集が行われると `rate()` を計算できます。

## 7. 集計方法と制約

[Telegrafの設定](telegraf/telegraf.conf)では、StarlarkでsFlowを解析し、`agent_ip`、`src_vtep`、`dst_vtep`、`vni` の組み合わせごとに以下の値を累積します。

| メトリクス | 1サンプルごとに加算する値 |
| --- | --- |
| `vxlan_samples_total` | 1 |
| `vxlan_packets_total` | `sampling_rate` |
| `vxlan_bytes_total` | `frame_length × sampling_rate` |

- サンプリング率の補正はTelegrafで行います。PromQLでさらに100倍する必要はありません。
- 送信停止後も累積値は保持され、平均区間を過ぎると推定レートは0に戻ります。監視先がDOWNの場合は、先に収集状態を確認してください。
- 集計値はTelegrafのメモリ上に保持され、再起動するとリセットされます。少数のVNIを対象とした検証用の構成です。
- 解析対象はAgent IPが `172.20.20.11` のsFlow v5、通常形式のFlow sample、EthernetのRaw packet header、外側IPv4のUDP宛先ポート4789です。別の装置で試す場合は、Telegrafの送信元IPの判定も変更してください。
